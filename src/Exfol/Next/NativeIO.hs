{-# LANGUAGE ScopedTypeVariables #-}

-- | Native terminal/file interpretation of the shared request protocol.
-- Standard streams remain shell-managed, allowing ordinary pipes/redirection.
module Exfol.Next.NativeIO (runNative) where

import Control.Monad (foldM)
import qualified Data.List as List
import qualified System.Directory as Directory
import qualified System.FilePath as Path
import qualified Control.Exception as Exception
import qualified Exfol.Next.IO as Effects
import qualified System.IO as IO

runNative :: Effects.Plan -> IO (Either String ())
runNative plan = catchIO $ do
  mapM_ configure [IO.stdin, IO.stdout, IO.stderr]
  Effects.runPlan handle plan
  where
    handle :: Effects.Request -> IO (Either String Effects.Response)
    handle request = catchIO $ case request of
      Effects.ReadLine -> do
        ended <- IO.hIsEOF IO.stdin
        line <- if ended then pure Nothing else Just <$> IO.hGetLine IO.stdin
        pure (Right (Effects.Line line))
      Effects.ReadText -> Right . Effects.Text <$> readStrict IO.stdin
      Effects.ReadFile path -> IO.withFile path IO.ReadMode $ \stream -> do
        configure stream
        Right . Effects.Text <$> readStrict stream
      Effects.Commit batch -> commit batch
      Effects.Write destination text -> do
        case destination of
          Effects.StandardOutput -> write IO.stdout text
          Effects.StandardError -> write IO.stderr text
          Effects.File path mode -> IO.withFile path (fileMode mode) $ \stream -> configure stream >> write stream text
        pure (Right Effects.Written)
    fileMode :: Effects.WriteMode -> IO.IOMode
    fileMode Effects.Replace = IO.WriteMode
    fileMode Effects.Append = IO.AppendMode

configure :: IO.Handle -> IO ()
configure stream = do
  IO.hSetEncoding stream IO.utf8
  IO.hSetNewlineMode stream IO.noNewlineTranslation

-- | Read text while leaving the owning handle open. EOF is successful empty text,
-- not lookup failure. This whole-stream operation buffers its input in memory.
readStrict :: IO.Handle -> IO String
readStrict stream = gather []
  where
    gather :: String -> IO String
    gather reversed = do
      ended <- IO.hIsEOF stream
      if ended then pure (reverse reversed) else do
        character <- IO.hGetChar stream
        gather (character : reversed)

-- | Flush prompts before a following read, and writes before handler return.
write :: IO.Handle -> String -> IO ()
write stream text = IO.hPutStr stream text >> IO.hFlush stream

catchIO :: IO (Either String a) -> IO (Either String a)
catchIO action = Exception.catch action (\(problem :: Exception.IOException) -> pure (Left (show problem)))

-- | One-file commit: prepare bytes in a sibling temporary file, close it,
-- then replace the pathname. Console output follows successful replacement.
-- This is not a multi-file transaction, lock or durability guarantee.
commit :: [Effects.Request] -> IO (Either String Effects.Response)
commit batch = case Effects.commitWrites batch of
  Left problem -> pure (Left problem)
  Right writes -> do
    let paths = List.nub [path | (Effects.File path _, _) <- writes]
    case paths of
      [] -> pure ()
      [path] -> do
        final <- foldM (collect path) Nothing writes
        case final of
          Nothing -> pure ()
          Just text -> replace path text
      _ -> pure () -- commitWrites already rejected multiple files.
    mapM_ emit writes
    pure (Right Effects.Written)
  where
    collect path prior (Effects.File current mode, text)
      | current == path = case mode of
          Effects.Replace -> pure (Just text)
          Effects.Append -> do
            base <- case prior of
              Just value -> pure value
              Nothing -> do
                exists <- Directory.doesFileExist path
                if exists then IO.withFile path IO.ReadMode (\stream -> configure stream >> readStrict stream) else pure ""
            pure (Just (base ++ text))
    collect _ prior _ = pure prior
    emit (Effects.StandardOutput, text) = write IO.stdout text
    emit (Effects.StandardError, text) = write IO.stderr text
    emit (Effects.File _ _, _) = pure ()

replace :: FilePath -> String -> IO ()
replace path text = Exception.bracketOnError
  (IO.openTempFile (Path.takeDirectory path) ".exfol-commit")
  (\(temporary, stream) -> ignore (IO.hClose stream) >> ignore (Directory.removeFile temporary))
  (\(temporary, stream) -> do
    configure stream
    write stream text
    IO.hClose stream
    exists <- Directory.doesFileExist path
    if exists then Directory.getPermissions path >>= Directory.setPermissions temporary else pure ()
    Directory.renameFile temporary path)
  where
    ignore :: IO () -> IO ()
    ignore action = Exception.catch action (\(_ :: Exception.IOException) -> pure ())
