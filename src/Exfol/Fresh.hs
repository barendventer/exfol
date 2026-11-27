-- | Injectable UUID sources. Providers produce one candidate per request;
-- uniqueness is validated by the evaluator rather than assumed of test supplies.
module Exfol.Fresh (Source, randomUUID, fromList, rotating, unavailable) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.UUID as UUID
import qualified Data.UUID.V4 as UUIDv4
import Exfol.Fresh.Source (Source, unavailable)
import qualified System.IO.Error as IOError

-- | Production UUIDv4 allocation. IO failures become evaluator diagnostics.
randomUUID :: Source IO
randomUUID = do
  result <- IOError.tryIOError UUIDv4.nextRandom
  pure (either (Left . IOError.ioeGetErrorString) Right result)

-- | Consume a deterministic list. Exhaustion is explicit, never fabricated entropy.
fromList :: Source (State.State [UUID.UUID])
fromList = do
  candidates <- State.get
  case candidates of
    [] -> pure (Left "UUID supply exhausted")
    candidate:rest -> State.put rest >> pure (Right candidate)

-- | Rotate a finite test supply. Reusing a candidate in the same evaluation is
-- rejected by the evaluator; reset supplies between independent tests as needed.
--
-- >>> import qualified Data.UUID as UUID
-- >>> State.evalState rotating [UUID.nil]
-- Right 00000000-0000-0000-0000-000000000000
rotating :: Source (State.State [UUID.UUID])
rotating = do
  candidates <- State.get
  case candidates of
    [] -> pure (Left "UUID supply exhausted")
    candidate:rest -> State.put (rest ++ [candidate]) >> pure (Right candidate)
