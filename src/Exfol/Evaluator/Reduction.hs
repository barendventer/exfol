{-# LANGUAGE GADTs #-}

-- | Optional, terminating interpretation of tagged symbolic values. Requests
-- remain ordinary tuple data. Declining to reduce is successful symbolic output,
-- not proof that the represented call succeeds or fails.
module Exfol.Evaluator.Reduction (reduce) where

import Exfol.Evaluator.Types
import Exfol.Evaluator.Runtime (Evaluation)
import qualified Exfol.Evaluator.Runtime as Runtime
import qualified Exfol.Evaluator.Context as Contexts
import qualified Exfol.Evaluator.Result as Results
import qualified Exfol.Evaluator.Value as Values
import qualified Exfol.Evaluator.Guard as Guards
import qualified Exfol.Pattern as Pattern
import qualified Exfol.Syntax as Syntax

-- | Self is bound by the selected recursion scheme, not by source spelling or
-- helper relation calls. A saved bound cannot be enlarged by reconstructing data.
data Scope where
  Unbound :: Scope
  Self :: Value -> Integer -> Scope

-- | Completion is transient interpreter bookkeeping, not applicationTag new value category.
-- A held request in an argument prevents executing applicationTag dependent application.
data Reduced = Reduced Alternative Bool

-- | Arguments are [applyTag,selfTag,quoteTag,program,input], or
-- [applyTag,selfTag,quoteTag,expression] to normalize applicationTag previously built value.
-- The initial depth limit bounds arbitrary applications independently of the
-- optional strict decrease check on self requests. Each call edge consumes depth;
-- tuple traversal descends finite syntax. Effects have already been resolved.
reduce :: Monad m => (Alternative -> Alternative -> Evaluation m [Alternative])
       -> Syntax.Located applicationTag -> Alternative -> Evaluation m [Alternative]
reduce apply node incoming = Contexts.withOperands [incoming] $ \operands -> case operands of
  [Ready (Tuple [applicationTag,selfTag,literalTag,program,input])] -> configured applicationTag selfTag literalTag $ do
    outputs <- invoke applicationTag selfTag literalTag 128 (Self program (Values.valueSize input)) program input
    pure [value | Reduced value _ <- outputs]
  [Ready (Tuple [applicationTag,selfTag,literalTag,expression])] -> configured applicationTag selfTag literalTag $ do
    outputs <- normalize applicationTag selfTag literalTag 128 Unbound expression
    pure [value | Reduced value _ <- outputs]
  [Ready (Logical _)] -> stopped incoming
  [Ready _] -> pure []
  [operand] -> stopped operand
  _ -> Runtime.failure node "Invalid private reducer arity"
  where
    configured applicationTag selfTag literalTag action
      | any Values.hasLogical [applicationTag,selfTag,literalTag] = stopped incoming
      | length (Values.unique [applicationTag,selfTag,literalTag]) /= 3 = pure []
      | otherwise = action
    stopped operand = pure [Pending (ReduceComputation (Results.alternativeWork operand))
      [StopDiagnostic (Syntax.location node) "Symbolic request vocabulary or reducer arguments are unresolved"]]

    held value = pure [Reduced (Ready value) False]
    scopeValue Unbound = Tuple []
    scopeValue (Self program bound) = Tuple [program,Integer bound]
    scopeOf (Tuple []) = Just Unbound
    scopeOf (Tuple [program,Integer bound]) | bound >= 0 = Just (Self program bound)
    scopeOf _ = Nothing
    protect literalTag True value = Tuple [literalTag,value]
    protect _ False value = value
    savedApply applicationTag target argument depth scope = Tuple [applicationTag,target,argument,Integer depth,scopeValue scope]
    savedSelf selfTag argument depth scope = Tuple [selfTag,argument,Integer depth,scopeValue scope]

    -- A finite tree traversal. New output trees are visited only after invoke,
    -- which decreases depth. Saved request limits can decrease but never reset.
    normalize applicationTag selfTag literalTag depth scope expression = case expression of
      Tuple [tag,value] | tag == literalTag -> pure [Reduced (Ready value) True]
      Tuple [tag,target,argument] | tag == applicationTag -> application applicationTag selfTag literalTag depth scope target argument
      Tuple [tag,argument] | tag == selfTag -> self applicationTag selfTag literalTag depth scope argument
      Tuple [tag,target,argument,Integer saved,encodedScope]
        | tag == applicationTag, saved >= 0, Just original <- scopeOf encodedScope ->
            application applicationTag selfTag literalTag (min depth saved) original target argument
      Tuple [tag,argument,Integer saved,encodedScope]
        | tag == selfTag, saved >= 0, Just original <- scopeOf encodedScope ->
            self applicationTag selfTag literalTag (min depth saved) original argument
      Tuple xs -> do
        children <- traverse (normalize applicationTag selfTag literalTag depth scope) xs
        combinations (suspend applicationTag selfTag literalTag . TupleComputation) children $ \values completed -> pure
          [Reduced (Ready (Tuple (if and completed then values else zipWith (protect literalTag) completed values))) (and completed)]
      _ -> pure [Reduced (Ready expression) True]

    application applicationTag selfTag literalTag depth scope target argument
      | depth <= 0 = held (savedApply applicationTag target argument 0 scope)
      | otherwise = do
          targets <- normalize applicationTag selfTag literalTag (depth-1) scope target
          arguments <- normalize applicationTag selfTag literalTag (depth-1) scope argument
          combinations (\parts -> suspend applicationTag selfTag literalTag (TupleComputation ([ValueOperand applicationTag] ++ parts ++ [ValueOperand (Integer depth),ValueOperand (scopeValue scope)]))) [targets,arguments] $ \values completed -> case values of
            [callee,input]
              | not (and completed) -> case completed of
                  [targetDone,inputDone] -> held (savedApply applicationTag (protect literalTag targetDone callee) (protect literalTag inputDone input) depth scope)
                  _ -> Runtime.failure node "Invalid private reduction completion arity"
              | otherwise -> invoke applicationTag selfTag literalTag depth scope callee input
            _ -> Runtime.failure node "Invalid private symbolic application arity"

    self applicationTag selfTag literalTag depth scope argument = case scope of
      Unbound -> held (savedSelf selfTag argument depth scope)
      Self program bound
        | depth <= 0 -> held (savedSelf selfTag argument 0 scope)
        | otherwise -> do
            arguments <- normalize applicationTag selfTag literalTag (depth-1) scope argument
            combinations (\parts -> suspend applicationTag selfTag literalTag (TupleComputation ([ValueOperand selfTag] ++ parts ++ [ValueOperand (Integer depth),ValueOperand (scopeValue scope)]))) [arguments] $ \values completed -> case values of
              [input]
                | not (and completed) -> held (savedSelf selfTag input depth scope)
                | Values.valueSize input >= bound -> held (savedSelf selfTag (Tuple [literalTag,input]) depth scope)
                | otherwise -> invoke applicationTag selfTag literalTag depth (Self program (Values.valueSize input)) program input
              _ -> Runtime.failure node "Invalid private symbolic self arity"

    -- Call the ordinary bounded evaluator once. Pending lookup becomes explicit
    -- request data; no hidden source names, allocation effects or Haskell closure
    -- escape into the symbolic value. All branch contexts are reattached.
    invoke applicationTag selfTag literalTag depth scope target argument
      | escapingLocals target = held (savedApply applicationTag (Tuple [literalTag,target]) (Tuple [literalTag,argument]) depth scope)
      | depth <= 0 = held (savedApply applicationTag target argument 0 scope)
      | otherwise = do
          outputs <- apply (Ready target) (Ready argument)
          concat <$> traverse (\output -> withReduced [output] $ \branches -> case branches of
            [Ready value] -> normalize applicationTag selfTag literalTag (depth-1) scope value
            [_] -> held (savedApply applicationTag (Tuple [literalTag,target]) (Tuple [literalTag,argument]) depth scope)
            _ -> Runtime.failure node "Invalid private reduction output arity") outputs

    -- Decline before allocating rule-local output variables: reissuing an
    -- original request must not freshen already escaping identities or retain
    -- unrelated existential context from a discarded partial lookup snapshot.
    escapingLocals (Logical _) = True
    escapingLocals (RelationValue relation) = any escapes (Guards.rules relation)
      where
        escapes (GuardedRule input output guards) = any (`notElem` Pattern.variableIds input)
          (concatMap Pattern.variableIds (output:map snd guards))
    escapingLocals _ = False

    -- Carry completion metadata through context merging without encoding it as
    -- an Exfol value, including when applicationTag joint obligation becomes pending.
    withReduced operands action = do
      tagged <- Contexts.withOperandsTagged operands $ \values -> do
        results <- action values
        pure [(done,value) | Reduced value done <- results]
      pure [Reduced value done | (done,value) <- tagged]

    -- Finite Cartesian products retain correlations through the context merger.
    -- A witness is never substituted for applicationTag symbolic result.
    suspend applicationTag selfTag literalTag work = Pending (ReduceComputation (TupleComputation
      [ValueOperand applicationTag,ValueOperand selfTag,ValueOperand literalTag,work])) []
    combinations fallback choices action = concat <$> traverse combine (sequence choices)
      where
        combine selected = withReduced [value | Reduced value _ <- selected] $ \operands ->
          case traverse ready operands of
            Just values -> action values [done | Reduced _ done <- selected]
            Nothing -> pure [Reduced (fallback (map Results.alternativeWork operands)) False]
        ready (Ready value) = Just value
        ready _ = Nothing
