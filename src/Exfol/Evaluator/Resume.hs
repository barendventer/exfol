{-# LANGUAGE GADTs #-}

-- | Explicit, one-pass resumption of finite resolved work. There are no source
-- thunks or effect providers here: a resumed value cannot allocate a tag again.
module Exfol.Evaluator.Resume (resume) where

import qualified Control.Monad as Monad
import Exfol.Evaluator.Types
import Exfol.Evaluator.Runtime (Evaluation)
import qualified Exfol.Evaluator.Runtime as Runtime
import qualified Exfol.Evaluator.Operation as Operations
import qualified Exfol.Evaluator.Context as Contexts
import qualified Exfol.Evaluator.Expression as Expression
import qualified Exfol.Evaluator.Result as Results
import qualified Exfol.Fresh.Source as Fresh
import qualified Exfol.Syntax as Syntax
import qualified Data.Map.Strict as Map

-- | Every assignment is an equation, not a request to overwrite a binding.
-- Targets must occur in this snapshot. Parse/evaluate supplied expressions in
-- its lexical environment, with fresh nominal allocation explicitly disabled.
-- An inconsistent assignment removes the branch; unsupported work stays pending.
resume :: Monad m => Residual -> [(Int, Syntax.Located Syntax.Expression)] -> Evaluation m [Alternative]
resume (Residual work environment diagnostics) assignments = do
  mapM_ validate assignments
  choices <- traverse (\(identifier, expression) -> do
    values <- Expression.expressionIn Fresh.unavailable [] environment expression
    pure [(identifier,value) | value <- values]) assignments
  concat <$> traverse (\equations -> do
    branches <- Monad.foldM (\branches (identifier,value) ->
      concat <$> traverse (Contexts.attachContext (Refinements (Map.singleton identifier value) [] [] [])) branches)
      [Pending work diagnostics] equations
    concat <$> traverse continue branches) (sequence choices)
  where
    validate (identifier, expression)
      | identifier `elem` Results.workVariables work = pure ()
      | otherwise = Runtime.failure expression "Refinement target is outside the residual's scope"
    continue (Pending refined _) = runWork refined
    continue branch = pure [branch]
    node = Syntax.Located spanOfWork ()
    spanOfWork = case diagnostics of
      StopDiagnostic location _:_ -> location
      [] -> Syntax.Span "<resume>" (Syntax.Position 1 1) (Syntax.Position 1 1)
    -- Structural recursion visits each saved child once. An unchanged operation
    -- is returned as Pending; it is never fed back into this traversal.
    runWork computation = case computation of
      ValueOperand value -> pure [Ready value]
      RefinedComputation bindings exclusions kinds properties child ->
        Contexts.withOperands [Contexts.makeResult (Tuple []) (Refinements (Map.fromList bindings) exclusions kinds properties), Pending child []] $ \operands ->
          case operands of
            [Ready _, Pending specialized _] -> runWork specialized
            _ -> pure [Pending computation diagnostics]
      OutsideComputation target input output -> combine [target,input,output] $ \operands -> case operands of
        [relation,value,result] -> Operations.outside node relation value result
        _ -> Runtime.failure node "Invalid private exclusion arity"
      LookupComputation target input -> combine [target,input] $ \operands -> case operands of
        [relation,value] | Operations.refutedRelation relation -> pure []
                         | otherwise -> Operations.apply node relation value
        _ -> Runtime.failure node "Invalid private lookup arity"
      ReduceComputation child -> combine [child] $ \operands -> case operands of
        [operand] -> Operations.reduce node operand
        _ -> Runtime.failure node "Invalid private reducer arity"
      TupleComputation children -> combine children $ \operands -> pure [case traverse ready operands of
        Just values -> Ready (Tuple values)
        Nothing -> Pending (TupleComputation (map Results.alternativeWork operands)) (concatMap Results.alternativeDiagnostics operands)]
      UnaryComputation operator child -> combine [child] $ \operands -> case operands of
        [operand] | Operations.refutedRelation operand -> pure []
                  | otherwise -> Operations.unaryAlternative node operator operand
        _ -> Runtime.failure node "Invalid private unary arity"
      BinaryComputation operator left right -> combine [left,right] $ \operands -> case operands of
        [first,second] | any Operations.refutedRelation operands -> pure []
                       | otherwise -> Operations.binaryAlternative node operator first second
        _ -> Runtime.failure node "Invalid private binary arity"
    combine children action = do
      alternatives <- traverse runWork children
      concat <$> traverse (\operands -> Contexts.withOperands operands action) (sequence alternatives)
    ready (Ready value) = Just value
    ready _ = Nothing
