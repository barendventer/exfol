{-# LANGUAGE GADTs #-}
{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE StandaloneDeriving #-}
{-# LANGUAGE PatternSynonyms #-}

-- | Bootstrap pure evaluator. Grammar algorithms live in Exfol source.
-- Symbolic recursion is data until an explicit fueled interpreter is requested.
module Exfol.Next.Evaluation (Value (..), project, prepareValue, bounded, apply, single, probeValues, reconstructValue, prepareValueWith, prepareBindingsWith, boundedWith, probeValuesWith, reconstructValueIn, reconstructValuesIn, hasLogicalContext, Inspection (CallInspection, CompleteInspection, StoppedInspection, MixedInspection), InspectionOutcome (..), inspectionOutcome, SavedLookup, inspectValuesWith, reconstructLookupIn, InspectionOptions (..), defaultInspectionOptions, InspectionDiagnostic (..), InspectionFailure (..), InspectionReport (..), FailureKind (..), StopReason (..), inspectValuesDetailedWith, InspectionCheckpoint, resumeInspectionWith, inspectValuesDetailedProfiledWith, reconstructValueInProfiled, reconstructValuesInProfiled, reconstructLookupInProfiled, reduceSelectionWith) where

import qualified Exfol.Next.Profile as Profile
import Control.Monad (filterM, foldM)
import Data.Kind (Type)
import qualified Control.Monad.Trans.Reader as Reader
import qualified Control.Monad.Trans.Except as Except
import qualified Data.Functor.Identity as Identity
import qualified Data.Set as Set
import qualified Data.UUID.Types as UUID
import qualified Exfol.Fresh.Source as Fresh
import qualified Control.Monad.Trans.Class as Trans
import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.List as List
import qualified Data.Map.Strict as Map
import qualified Exfol.Next.Syntax as Syntax
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Core as Core
import Exfol.Next.Feedback
  ( InspectionOptions (..), defaultInspectionOptions, FailureKind (..), StopReason (..)
  , InspectionDiagnostic (..), InspectionFailure (..)
  )

data InspectionReport = InspectionReport
  { reportBindings :: [([String], [Value])]
  , reportInspection :: Inspection
  , reportDiagnostics :: [InspectionDiagnostic]
  , reportDiagnosticsTruncated :: Bool
  , reportCheckpoint :: Maybe InspectionCheckpoint
  } deriving (Show)

data Key = ApplicationContexts | Conditions | Required | Refinement [Int] | LogicalBinding Int | Source [String] | Generated Int | ModuleScope | SpreadExports | NamespaceDefinition String deriving (Eq, Ord, Show)
-- | Immutable lexical bindings have separate successful and pending stores.
-- Pending work is evaluator machinery, never a language Value. Every stored
-- continuation captures only earlier bindings, giving a finite acyclic graph.
-- NamespaceDefinition entries in the pending map are earlier construction
-- snapshots, not unfinished user bindings. Completion and refresh inspect only
-- actual Source exports and SpreadExports, never this private history.
data Environment = Environment
  { successfulBindings :: Map.Map Key [Value]
  , pendingBindings :: Map.Map Key Work
  , bindingOrigins :: Map.Map Key Int
  , completedBindings :: Map.Map Int [Value]
  } deriving (Eq, Show)

emptyEnvironment :: Environment
emptyEnvironment = Environment Map.empty Map.empty Map.empty Map.empty

envLookup :: Key -> Environment -> Maybe [Value]
envLookup key = Map.lookup key . successfulBindings

envInsert :: Key -> [Value] -> Environment -> Environment
envInsert key values environment = environment
  { successfulBindings = Map.insert key values (successfulBindings environment)
  , pendingBindings = Map.delete key (pendingBindings environment)
  , completedBindings = case Map.lookup key (bindingOrigins environment) of
      Nothing -> completedBindings environment
      Just origin -> Map.insert origin values (completedBindings environment) }

envPending :: Key -> Work -> Environment -> Environment
envPending key work environment = environment
  { successfulBindings = Map.delete key (successfulBindings environment)
  , pendingBindings = Map.insert key work (pendingBindings environment)
  , completedBindings = case Map.lookup key (bindingOrigins environment) of
      Nothing -> completedBindings environment
      Just origin -> Map.delete origin (completedBindings environment) }

envDelete :: Key -> Environment -> Environment
envDelete key environment = environment
  { successfulBindings = Map.delete key (successfulBindings environment)
  , pendingBindings = Map.delete key (pendingBindings environment)
  , bindingOrigins = Map.delete key (bindingOrigins environment) }

envMember :: Key -> Environment -> Bool
envMember key environment = Map.member key (successfulBindings environment)
  || Map.member key (pendingBindings environment)

envToList :: Environment -> [(Key,[Value])]
envToList = Map.toList . successfulBindings

envElems :: Environment -> [[Value]]
envElems = Map.elems . successfulBindings

envFromList :: [(Key,[Value])] -> Environment
envFromList values = Environment (Map.fromList values) Map.empty Map.empty Map.empty

envUnion :: Environment -> Environment -> Environment
envUnion left right =
  let merged = Environment
        (Map.union (successfulBindings left) (Map.filterWithKey (\key _ -> not (envMember key left)) (successfulBindings right)))
        (Map.union (pendingBindings left) (Map.filterWithKey (\key _ -> not (envMember key left)) (pendingBindings right)))
        (Map.union (bindingOrigins left) (bindingOrigins right))
        (Map.union (completedBindings left) (completedBindings right))
      contexts = List.nub (applicationContexts left ++ applicationContexts right)
  in if null contexts then merged else merged
    { pendingBindings = Map.insert ApplicationContexts (ConstructCloud contexts) (pendingBindings merged) }

envFilter :: (Key -> [Value] -> Bool) -> Environment -> Environment
envFilter predicate environment = Environment
  (Map.filterWithKey predicate (successfulBindings environment))
  (Map.filterWithKey (\key _ -> predicate key []) (pendingBindings environment))
  (Map.filterWithKey (\key _ -> predicate key []) (bindingOrigins environment))
  (completedBindings environment)

envFind :: [Value] -> Key -> Environment -> [Value]
envFind fallback key = Map.findWithDefault fallback key . successfulBindings

envLookupGE :: Key -> Environment -> Maybe (Key,[Value])
envLookupGE key = Map.lookupGE key . successfulBindings


mapEnvironment :: (Value -> Value) -> Environment -> Environment
mapEnvironment transform environment = Environment
  (Map.map (map transform) (successfulBindings environment))
  (Map.map (mapWork transform) (pendingBindings environment))
  (bindingOrigins environment)
  -- Completion entries are immutable execution snapshots, not semantic
  -- captures. Substituting through them can manufacture a cycle when a cached
  -- logical value resolves to a closure carrying that same cache. Resolve a
  -- snapshot only when its occurrence is demanded, in the caller's scope.
  (completedBindings environment)

traverseEnvironment :: Monad m => ([Value] -> m [Value]) -> Environment -> m Environment
traverseEnvironment transform environment = do
  values <- mapM transform (successfulBindings environment)
  pure environment { successfulBindings = values }

resolveEnvironment :: Environment -> Environment -> Environment
resolveEnvironment scope captured = (mapEnvironment (resolve scope) captured)
  { completedBindings = Map.union (completedBindings scope)
      (completedBindings captured) }

mapWork :: (Value -> Value) -> Work -> Work
mapWork transform work = case work of
  BindingOccurrence origin support target -> BindingOccurrence origin support (recur target)
  Evaluated value -> Evaluated (transform value)
  StrictOperands operands target -> StrictOperands [(recur proof,recur snapshot) | (proof,snapshot) <- operands] (recur target)
  Application f x -> Application (recur f) (recur x)
  Alternatives xs -> Alternatives (map recur xs)
  ConstructCloud xs -> ConstructCloud (map recur xs)
  ConstructRow k v -> ConstructRow (recur k) (recur v)
  Precipitation x -> Precipitation (recur x)
  Guarded x c -> Guarded (recur x) (recur c)
  Complement x -> Complement (recur x)
  Scoped scope x -> Scoped (mapEnvironment transform scope) (recur x)
  Shared bindings body captured -> Shared [(i,recur x) | (i,x) <- bindings]
    body (mapEnvironment transform captured)
  ModuleExports boundary name keys captured -> ModuleExports boundary name keys (mapEnvironment transform captured)
  Deferred expression captured -> Deferred expression (mapEnvironment transform captured)
  where recur = mapWork transform

-- | Finite contribution requirements. Positive equations come from successful
-- matching; negative equations come only from exact unconditional comparisons.
-- Existence retains a successful logical operand as dependency support, without
-- assigning its payload or certifying an independent equality. All references
-- stay immutable rather than becoming ambient-resolved substitutions.
data LeafRequirement
  = PositiveEquation Value Value
  | NegativeEquation Value Value
  | Existence Value
  deriving (Eq, Show)

mapLeafRequirement :: (Value -> Value) -> LeafRequirement -> LeafRequirement
mapLeafRequirement transform (PositiveEquation left right) =
  PositiveEquation (transform left) (transform right)
mapLeafRequirement transform (NegativeEquation left right) =
  NegativeEquation (transform left) (transform right)
mapLeafRequirement transform (Existence value) = Existence (transform value)

requirementValues :: [LeafRequirement] -> [Value]
requirementValues = concatMap operands
  where
    operands (Existence value) = [value]
    operands fact = let (left,right) = equationEndpoints fact in [left,right]

equationEndpoints :: LeafRequirement -> (Value,Value)
equationEndpoints (PositiveEquation left right) = (left,right)
equationEndpoints (NegativeEquation left right) = (left,right)
equationEndpoints (Existence value) = (value,value)

data Value where
  -- Existing successful data with finite retained declaration constraints.
  -- A pending declaration is not an output and proves no lookup existence.
  -- Whole-association guards stay deferred in the Rule's output scope. The
  -- count identifies only the leading guards that originated on the callee.
  -- Producers enforce a positive count, direct Rule payload and enough guards.
  RuleGuard :: Int -> Value -> Value
  ProducedEvidence :: [LeafRequirement] -> Value -> Value
  OwnedGuard :: [LeafRequirement] -> Value -> Value
  ContextualValue :: [Work] -> Value -> Value
  Solved :: [(Int, Value)] -> Value -> Value
  Logical :: Int -> Value
  Restricted :: [(Value, Value)] -> Value -> Value
  Symbol :: UUID.UUID -> Value
  StringValue :: String -> Value
  IntegerValue :: Integer -> Value
  Row :: Value -> Value -> Value
  Cloud :: [Value] -> Value
  Rule :: Core.Expression -> Core.Expression -> Environment -> Value
  Operation :: String -> [Value] -> Value
  Sealed :: Value -> Value

-- | Inspection completion is separate from successful language values. A saved
-- lookup is not an argument, cloud member, or logical-variable solution.
-- | Evaluated producer evidence is separate from ordinary outcomes. It is
-- consumed only by negative availability/reconstruction; computed source frames
-- always use 'inspectionWork'. The wrapper prevents producer evidence being
-- accidentally passed as executable checkpoint work.
newtype ProducerEvidence = ProducerEvidence Work
  deriving (Eq, Show)

data Inspection = Inspected
  { inspectionProducer :: Maybe ProducerEvidence
  , inspectionBody :: InspectionBody
  }

data InspectionBody where
  CallBody :: [Value] -> Inspection -> InspectionBody
  CompleteBody :: [Value] -> InspectionBody
  StoppedBody :: SavedLookup -> InspectionBody
  MixedBody :: [Value] -> SavedLookup -> InspectionBody

pattern CallInspection :: [Value] -> Inspection -> Inspection
pattern CallInspection worlds target <- Inspected _ (CallBody worlds target)
  where CallInspection worlds target = Inspected Nothing (CallBody worlds target)
pattern CompleteInspection :: [Value] -> Inspection
pattern CompleteInspection values <- Inspected _ (CompleteBody values)
  where CompleteInspection values = Inspected Nothing (CompleteBody values)
pattern StoppedInspection :: SavedLookup -> Inspection
pattern StoppedInspection saved <- Inspected _ (StoppedBody saved)
  where StoppedInspection saved = Inspected Nothing (StoppedBody saved)
pattern MixedInspection :: [Value] -> SavedLookup -> Inspection
pattern MixedInspection values saved <- Inspected _ (MixedBody values saved)
  where MixedInspection values saved = Inspected Nothing (MixedBody values saved)
{-# COMPLETE CallInspection, CompleteInspection, StoppedInspection, MixedInspection #-}

instance Show Inspection where
  showsPrec precedence result = case result of
    CallInspection worlds target -> showParen (precedence > 10)
      (showString "CallInspection " . showsPrec 11 worlds . showChar ' ' . showsPrec 11 target)
    CompleteInspection values -> showParen (precedence > 10)
      (showString "CompleteInspection " . showsPrec 11 values)
    StoppedInspection saved -> showParen (precedence > 10)
      (showString "StoppedInspection " . showsPrec 11 saved)
    MixedInspection values saved -> showParen (precedence > 10)
      (showString "MixedInspection " . showsPrec 11 values . showChar ' ' . showsPrec 11 saved)

setInspectionProducer :: ProducerEvidence -> Inspection -> Inspection
setInspectionProducer producer result = result { inspectionProducer = Just producer }

producerWork :: Inspection -> Work
producerWork result = case inspectionProducer result of
  Just (ProducerEvidence work) -> work
  Nothing -> inspectionWork result

-- Outcome-only transformations preserve their producer record explicitly.
-- They neither compare full captured environments nor merge the same record
-- repeatedly. Semantic constructors below assemble new complete evidence.
carryInspectionProducer :: Inspection -> Inspection -> Inspection
carryInspectionProducer original result = case inspectionProducer original of
  Nothing -> result
  Just producer -> setInspectionProducer producer result

-- A negative observation can change when its conditional support is refined.
-- Keep its evaluated operand checkpoint even if the current observation has no
-- outputs. Only explicit complement snapshots qualify; producer syntax is not
-- a replayable computation. Ground checkpoints cannot change under refinement.
negativeRecheck :: Inspection -> Maybe Work
negativeRecheck result = case inspectionProducer result of
  Just (ProducerEvidence work) | negative work && not (null (concatMap logicalIds (workValues work))) -> Just work
  _ -> Nothing
  where
    negative (Scoped _ target) = negative target
    negative Complement {} = True
    negative _ = False

retainWorkOrigin :: Work -> Work -> Work
retainWorkOrigin (BindingOccurrence origin support _) target = BindingOccurrence origin support target
retainWorkOrigin _ target = target

-- A completed invocation contributes its executed body's producer roles in
-- addition to operand availability. The neutral snapshot is metadata only;
-- it never executes the body's original invocation again.
applicationProducer :: Work -> Inspection -> Work -> Inspection -> Inspection -> Work
applicationProducer functionProof functions argumentProof arguments result =
  StrictOperands ([(functionProof,inspectionWork functions),
    (argumentProof,inspectionWork arguments)] ++ body) (inspectionWork result)
  where
    body = case inspectionProducer result of
      Nothing -> []
      Just (ProducerEvidence work) -> [(work,Evaluated (Cloud []))]

-- Outcome and capability safety are separate. These combinators are the only
-- metadata constructors: alternatives union worlds; sequential operations admit
-- them jointly. All admission shares the mandatory reduction budget.
callWorlds :: Inspection -> [Value]
callWorlds (CallInspection worlds _) = worlds
callWorlds _ = [Cloud []]

withoutCallWorlds :: Inspection -> Inspection
withoutCallWorlds wrapped@(CallInspection _ result) =
  carryInspectionProducer wrapped (withoutCallWorlds result)
withoutCallWorlds result = result

setCallWorlds :: [Value] -> Inspection -> Inspection
setCallWorlds worlds result = carryInspectionProducer result
  (if Cloud [] `elem` worlds then withoutCallWorlds result
   else CallInspection (List.nub worlds) (withoutCallWorlds result))

withCallWorlds :: Monad m => [Value] -> Inspection -> Evaluation m Inspection
withCallWorlds worlds result = do
  admitted <- concatMapM (\left -> concatMapM (\right -> do
    scopes <- admit emptyEnvironment left >>= concatMapM (`admit` right)
    pure [scopeResult scope (Cloud []) | scope <- scopes]) (callWorlds result)) worlds
  pure (setCallWorlds admitted result)

mapCallInspection :: Monad m => (Inspection -> Evaluation m Inspection)
  -> Inspection -> Evaluation m Inspection
mapCallInspection transform result = transform (withoutCallWorlds result)
  >>= withCallWorlds (callWorlds result)

-- | Exhaustive external outcome after semantic context reification. Internal
-- call metadata is deliberately not silently erased by this view.
data InspectionOutcome where
  CompleteOutcome :: [Value] -> InspectionOutcome
  StoppedOutcome :: SavedLookup -> InspectionOutcome
  MixedOutcome :: [Value] -> SavedLookup -> InspectionOutcome

inspectionOutcome :: Inspection -> Maybe InspectionOutcome
inspectionOutcome result = case inspectionBody result of
  CompleteBody values -> Just (CompleteOutcome values)
  StoppedBody saved -> Just (StoppedOutcome saved)
  MixedBody values saved -> Just (MixedOutcome values saved)
  CallBody {} -> Nothing

-- Reify successful safety worlds onto existing values or saved scoped work.
-- This never resumes a pending lookup or establishes its output existence.
reifyInspection :: Monad m => Inspection -> Evaluation m Inspection
reifyInspection wrapped@(CallInspection worlds target) = do
  scopes <- concatMapM (admit emptyEnvironment) worlds
  values <- concatMapM (\scope -> concatMapM (attach scope) (knownValues target)) scopes
  pure (carryInspectionProducer wrapped (case withoutCallWorlds target of
    CompleteInspection _ -> CompleteInspection (List.nub values)
    _ | null scopes -> CompleteInspection []
      | null values -> StoppedInspection (SavedLookup (inspectionWork wrapped) emptyEnvironment)
      | otherwise -> MixedInspection (List.nub values) (SavedLookup (inspectionWork wrapped) emptyEnvironment)))
reifyInspection result = pure result

-- | Finite structural continuations. Evaluated leaves are successful values;
-- the tree itself is inspection machinery and is never an admitted value.
-- ModuleExports closes one immutable export context without pretending that its
-- unfinished interface is already a successful relation.
data ExportBoundary where
  ModuleBoundary :: ExportBoundary
  NamespaceBoundary :: ExportBoundary
  deriving (Eq, Show)

data Work where
  Evaluated :: Value -> Work
  -- Producer evidence is inspected only by finite availability analysis. The
  -- second component is the computed snapshot used by execution and source.
  -- Keeping both roles retains strict prerequisites even for an empty tail.
  StrictOperands :: [(Work,Work)] -> Work -> Work
  Application :: Work -> Work -> Work
  Alternatives :: [Work] -> Work
  ConstructCloud :: [Work] -> Work
  ConstructRow :: Work -> Work -> Work
  Precipitation :: Work -> Work
  Guarded :: Work -> Work -> Work
  Complement :: Work -> Work
  Scoped :: Environment -> Work -> Work
  Shared :: [(Int, Work)] -> Core.Expression -> Environment -> Work
  ModuleExports :: ExportBoundary -> String -> [String] -> Environment -> Work
  BindingOccurrence :: Int -> [Int] -> Work -> Work
  Deferred :: Core.Expression -> Environment -> Work
  deriving (Eq, Show)

data SavedLookup where
  SavedLookup :: Work -> Environment -> SavedLookup
  deriving (Show)

-- Clouds denote sets; rule equality here only recognizes identical scoped syntax.
instance Eq Value where
  RuleGuard a x == RuleGuard b y = a == b && x == y
  ProducedEvidence a x == ProducedEvidence b y = a == b && x == y
  OwnedGuard a x == OwnedGuard b y = a == b && x == y
  ContextualValue a x == ContextualValue b y = a == b && x == y
  Solved a x == Solved b y = a == b && x == y
  Logical a == Logical b = a == b
  Restricted a x == Restricted b y = a == b && x == y
  Symbol a == Symbol b = a == b
  StringValue a == StringValue b = a == b
  IntegerValue a == IntegerValue b = a == b
  Row k v == Row l w = k == l && v == w
  Cloud a == Cloud b
    | Just ka <- rowKeys a, Just kb <- rowKeys b,
      ka == kb, length ka == length (List.nub ka) = a == b
    | otherwise = a == b || (all (`elem` b) a && all (`elem` a) b)
  -- Execution caches/owner maps do not change a closure's representation.
  -- Retain its actual syntax, pending occurrence IDs and semantic captures;
  -- this does not claim alpha or extensional equality of differing rules.
  Rule p r e == Rule q s f = p == q && r == s && semanticEnvironment e == semanticEnvironment f
  Operation n a == Operation m b = n == m && a == b
  Sealed a == Sealed b = a == b
  Sealed a == b = a == b
  a == Sealed b = a == b
  _ == _ = False
deriving instance Show Value

-- Ordered unique-key tables have only one possible correspondence. Avoid
-- repeatedly comparing their nested values through general set membership.
rowKeys :: [Value] -> Maybe [Value]
rowKeys = mapM key
  where
    key (Row k _) = Just k
    key _ = Nothing

data EvaluationState = EvaluationState
  { nextLogical :: Int
  , logicalNames :: Map.Map Int String
  -- Replacement references belong to the unchanged enclosing source scope.
  , externalLogicalReferences :: Map.Map Int Syntax.Expression
  , externalLogicalIdentifiers :: Set.Set Int
  , coreSelectionOnly :: Bool
  , fuel :: Int
  , identities :: Set.Set UUID.UUID
  , symbolNames :: Map.Map UUID.UUID [String]
  , reservedNames :: Set.Set String
  , sourceOccurrences :: Map.Map Int Syntax.Expression
  , occurrenceCompletions :: Map.Map Int [Completion]
  -- Shared leaf occurrences selected before rendering. References and their
  -- definitions are private lexical source binders, never public module keys.
  , sourceSharedWork :: Map.Map Int Work
  , sourceThunkReferences :: Map.Map Int Syntax.Expression
  , sourceThunkDefinitions :: [(String,Syntax.Expression)]
  , localReductionQuotas :: [Integer]
  , diagnosticSettings :: (Int,Int)
  , diagnosticEvents :: [(Work,InspectionDiagnostic)]
  , diagnosticEventsTruncated :: Bool
  , traceRequested :: Bool
  , proofDiagnosticsEnabled :: Bool
  , proofDiagnostics :: [InspectionDiagnostic]
  , proofDiagnosticsTruncated :: Bool
  }

-- | An operational memo is applicable only in the same logical world. Its
-- support is recorded independently of normalized results, which may erase the
-- assignments that justified completion. It never enters semantic values or
-- source reconstruction.
data CompletionContext = CompletionContext [(Int,Value)] [(Value,Value)] [([Int],[Value])] [Work] Work
  deriving (Eq, Show)
data Completion = Completion CompletionContext Inspection deriving (Show)

-- | Finite dependency closure: every growth step adds an ID from the finite
-- scope/work graph. Saved-work fingerprints retain inner scoped facts; raw
-- caches are excluded without traversing them, preserving the OOM invariant.
completionContext :: Environment -> [Int] -> Work -> CompletionContext
completionContext scope original work =
  let initial = List.nub original
      assignments = [(i,v) | (LogicalBinding i,vs) <- envToList scope, v <- vs]
      restrictions = contextRestrictions scope
      refinements = refinementEntries scope
      contexts = applicationContexts scope
      edges = [i:logicalIds v | (i,v) <- assignments]
        ++ [logicalIds a ++ logicalIds b | (a,b) <- restrictions]
        ++ [ids ++ concatMap logicalIds values | (ids,values) <- refinements]
        ++ [concatMap logicalIds (workValues context) | context <- contexts]
      connected ids = let more = List.nub (ids ++ concat [edge | edge <- edges, any (`elem` ids) edge])
                      in if more == ids then ids else connected more
      support = connected initial
      touches = any (`elem` support)
  in CompletionContext [(i,semanticValue (resolve scope (Logical i))) | i <- List.sort support]
       [(semanticValue a,semanticValue b) | (a,b) <- restrictions, touches (logicalIds a ++ logicalIds b)]
       [(ids,map semanticValue values) | (ids,values) <- refinements, touches ids]
       [semanticWork context | context <- contexts, touches (concatMap logicalIds (workValues context))]
       (semanticWork work)

-- | Memoize complete results or explicit progress, preserving their distinction.
-- Occurrence IDs are private, freshened together with each imported context;
-- this state is initialized per probe and never installs solver substitutions.
memoOccurrence :: Monad m => Environment -> Int -> [Int] -> Work -> Evaluation m Inspection -> Evaluation m Inspection
memoOccurrence scope origin support work action = do
  state <- State.get
  let context = completionContext scope support work
      cached = [result | Completion saved result <- Map.findWithDefault [] origin (occurrenceCompletions state), saved == context]
  result <- case cached of
    previous:_ -> attachInspection scope previous >>= retainOccurrence origin support
    [] -> action
  let checkpoint = completionCheckpoint scope context origin result
  State.modify (\current -> current
    { occurrenceCompletions = Map.alter
        (Just . (Completion context checkpoint :) . filter (\(Completion saved _) -> saved /= context) . maybe [] id)
        origin (occurrenceCompletions current) })
  pure result

-- | Progress retains its stopped/mixed status and already evaluated leaves.
-- Remove the current occurrence wrapper inside its own saved checkpoint to
-- avoid a memo-hit/resume cycle; callers receive that wrapper again on return.
completionCheckpoint :: Environment -> CompletionContext -> Int -> Inspection -> Inspection
completionCheckpoint scope context origin result = preserve (case result of
  CallInspection worlds target -> setCallWorlds (map value worlds)
    (completionCheckpoint scope context origin target)
  CompleteInspection values -> CompleteInspection (map value values)
  StoppedInspection saved -> StoppedInspection (savedCheckpoint saved)
  MixedInspection values saved -> MixedInspection (map value values) (savedCheckpoint saved)
  )
  where
    preserve outcome = case inspectionProducer result of
      Nothing -> outcome
      Just (ProducerEvidence proof) -> setInspectionProducer
        (ProducerEvidence (completionWork scope context proof)) outcome
    value = completionPayload scope context
    savedCheckpoint (SavedLookup target saved) = SavedLookup
      (completionWork scope context (withoutSelf target)) (completionEnvironment scope context saved)
    withoutSelf (BindingOccurrence current _ target) | current == origin = target
    withoutSelf target = target

completionRetains :: Environment -> CompletionContext -> Int -> Bool
completionRetains scope (CompletionContext inputs _ _ _ _) i =
  i `elem` map fst inputs || i `notElem` ambient
  where ambient = List.nub ([j | (LogicalBinding j,_) <- envToList scope]
          ++ logicalIds (scopeResult scope (Cloud [])))

completionEnvironment :: Environment -> CompletionContext -> Environment -> Environment
completionEnvironment scope context saved = (mapEnvironment (completionPayload scope context) (envFilter keep saved))
  { pendingBindings = Map.map (completionWork scope context)
      (Map.update retainedContexts ApplicationContexts (pendingBindings saved)) }
  where
    retainedContexts (ConstructCloud contexts) = case
      [work | work <- contexts, any (completionRetains scope context) (concatMap logicalIds (workValues work))] of
        [] -> Nothing
        retained -> Just (ConstructCloud retained)
    retainedContexts work = Just work
    keep (LogicalBinding i) _ = completionRetains scope context i
    keep (Refinement ids) _ = null ids || any (completionRetains scope context) ids
    keep _ _ = True

completionWork :: Environment -> CompletionContext -> Work -> Work
completionWork scope context target = case target of
  Scoped saved inner -> Scoped (environment saved) (work inner)
  Deferred expression saved -> Deferred expression (environment saved)
  Shared bindings body saved -> Shared [(i,work inner) | (i,inner) <- bindings] body (environment saved)
  ModuleExports boundary name keys saved -> ModuleExports boundary name keys (environment saved)
  BindingOccurrence current ids inner -> BindingOccurrence current ids (work inner)
  Evaluated actual -> Evaluated (completionPayload scope context actual)
  StrictOperands operands result -> StrictOperands [(work proof,work snapshot) | (proof,snapshot) <- operands] (work result)
  Application f x -> Application (work f) (work x)
  Alternatives members -> Alternatives (map work members)
  ConstructCloud members -> ConstructCloud (map work members)
  ConstructRow key actual -> ConstructRow (work key) (work actual)
  Precipitation inner -> Precipitation (work inner)
  Guarded inner condition -> Guarded (work inner) (work condition)
  Complement inner -> Complement (work inner)
  where
    work = completionWork scope context
    environment = completionEnvironment scope context

-- Operational maps do not participate in applicability. Saved lexical values,
-- substitutions and remaining expression structure do: two specialized copies
-- of the same source occurrence can retain different inner worlds.
semanticWork :: Work -> Work
semanticWork work = case work of
  BindingOccurrence origin support target -> BindingOccurrence origin support (recur target)
  Evaluated value -> Evaluated (semanticValue value)
  StrictOperands operands target -> StrictOperands [(recur proof,recur snapshot) | (proof,snapshot) <- operands] (recur target)
  Application f x -> Application (recur f) (recur x)
  Alternatives members -> Alternatives (map recur members)
  ConstructCloud members -> ConstructCloud (map recur members)
  ConstructRow key result -> ConstructRow (recur key) (recur result)
  Precipitation target -> Precipitation (recur target)
  Guarded target condition -> Guarded (recur target) (recur condition)
  Complement target -> Complement (recur target)
  Scoped saved target -> Scoped (semanticEnvironment saved) (recur target)
  Shared bindings body saved -> Shared [(i,recur target) | (i,target) <- bindings] body (semanticEnvironment saved)
  ModuleExports boundary name keys saved -> ModuleExports boundary name keys (semanticEnvironment saved)
  Deferred expression saved -> Deferred expression (semanticEnvironment saved)
  where recur = semanticWork

semanticEnvironment :: Environment -> Environment
semanticEnvironment scope = Environment
  (Map.map (map semanticValue) (successfulBindings scope))
  (Map.map semanticWork (pendingBindings scope)) Map.empty Map.empty

semanticValue :: Value -> Value
semanticValue value = case value of
  RuleGuard count result -> RuleGuard count (semanticValue result)
  ProducedEvidence facts result -> ProducedEvidence (map (mapLeafRequirement semanticValue) facts) (semanticValue result)
  OwnedGuard facts result -> OwnedGuard (map (mapLeafRequirement semanticValue) facts) (semanticValue result)
  Rule input output captured -> Rule input output (semanticEnvironment captured)
  ContextualValue contexts result -> ContextualValue (map semanticWork contexts) (semanticValue result)
  Solved bindings result -> Solved [(i,semanticValue target) | (i,target) <- bindings] (semanticValue result)
  Restricted conditions result -> Restricted [(semanticValue a,semanticValue b) | (a,b) <- conditions] (semanticValue result)
  Row key result -> Row (semanticValue key) (semanticValue result)
  Cloud members -> Cloud (map semanticValue members)
  Operation name operands -> Operation name (map semanticValue operands)
  Sealed interface -> Sealed (semanticValue interface)
  _ -> value

-- Strip caller-only proof facts from memoized outputs, then reattach the
-- current caller on a hit. Otherwise an irrelevant branch-local assignment can
-- leak from the first caller to another caller of the same binding.
completionPayload :: Environment -> CompletionContext -> Value -> Value
completionPayload scope context@(CompletionContext _ _ _ _ _) = prune
  where
    retained = completionRetains scope context
    prune value = case value of
      RuleGuard count result -> RuleGuard count (prune result)
      ProducedEvidence facts result -> ProducedEvidence (map (mapLeafRequirement prune) facts) (prune result)
      OwnedGuard facts result -> OwnedGuard (map (mapLeafRequirement prune) facts) (prune result)
      ContextualValue contexts result -> withApplicationContexts
        [completionWork scope context work | work <- contexts,
          any retained (concatMap logicalIds (workValues work))] (prune result)
      Solved bindings result ->
        let kept = [(i,prune target) | (i,target) <- bindings, retained i]
            next = prune result
        in if null kept then next else Solved kept next
      Restricted conditions result -> restrict
        [(prune a,prune b) | (a,b) <- conditions,
          let ids = logicalIds a ++ logicalIds b,
          null ids || any retained ids] (prune result)
      Rule input output captured -> Rule input output (completionEnvironment scope context captured)
      Row key result -> Row (prune key) (prune result)
      Cloud members -> Cloud (map prune members)
      Operation name operands -> Operation name (map prune operands)
      Sealed interface -> Sealed (prune interface)
      _ -> value

-- | Private effect instructions retain the actual monadic continuation. No
-- caller effect is stored in a checkpoint: nominal allocation is interpreted
-- only when its instruction is reached. Pausing therefore never replays a
-- declaration, match, or already performed allocation.
data EvaluationSteps (m :: Type -> Type) a
  = Finished a
  | AllocateIdentity (Either String UUID.UUID -> EvaluationSteps m a)
  | Checkpoint StopReason EvaluationState Observation (Maybe SavedLookup) (InspectionOptions -> EvaluationSteps m a)

instance Functor (EvaluationSteps m) where
  fmap f action = action >>= pure . f
instance Applicative (EvaluationSteps m) where
  pure = Finished
  functions <*> arguments = functions >>= \f -> fmap f arguments
instance Monad (EvaluationSteps m) where
  Finished value >>= continue = continue value
  AllocateIdentity continue >>= next = AllocateIdentity (\value -> continue value >>= next)
  Checkpoint reason state observation source continue >>= next = Checkpoint reason state observation source (\options -> continue options >>= next)

-- The parameter is phantom; retagging performs no evaluation or allocation.
retagSteps :: EvaluationSteps m a -> EvaluationSteps n a
retagSteps action = case action of
  Finished value -> Finished value
  AllocateIdentity continue -> AllocateIdentity (retagSteps . continue)
  Checkpoint reason state observation source continue -> Checkpoint reason state observation source (retagSteps . continue)

newtype InspectionCheckpoint = InspectionCheckpoint
  (InspectionOptions -> EvaluationSteps Identity.Identity (Either EvaluationFault (InspectionReport, EvaluationState), Observation))
instance Show InspectionCheckpoint where
  show _ = "<inspection checkpoint>"

data EvaluationFault = EvaluationFault InspectionFailure EvaluationState

-- | A source checkpoint is separate from the exact operational continuation.
-- The current leaf and its enclosing source frames contain only immutable Work.
-- Frames are lexical Reader scopes: returning from an operand cannot leave a
-- stale frame behind, and resumption retains the same scope automatically.
-- UnavailableSource is the default until a whole query is certified below.
data SourceContext
  = UnavailableSource
  | SourceContext (Work -> Work) Work

-- Observation is below ExceptT and semantic StateT: caught capability faults
-- and branch-local semantic rollback cannot discard consumed measurement work.
-- No semantic value, context or source is retained by this fixed-size state.
data Observation = Observation !Bool !Profile.Phase !Profile.Profile

type Evaluation m = State.StateT EvaluationState (Reader.ReaderT SourceContext
  (Except.ExceptT EvaluationFault (State.StateT Observation (EvaluationSteps m))))

-- | Replace only the active leaf, preserving all enclosing application frames.
withSourceLeaf :: Monad m => Work -> Evaluation m a -> Evaluation m a
withSourceLeaf work = State.mapStateT (Reader.local replace)
  where
    replace UnavailableSource = UnavailableSource
    replace (SourceContext outer _) = SourceContext outer (outer work)

-- | During a child instruction retain completed siblings as semantic Work and
-- future siblings as Deferred syntax. Folding the finite frame stack does not
-- evaluate either one or consume semantic fuel.
withSourceFrame :: Monad m => (Work -> Work) -> Work -> Evaluation m a -> Evaluation m a
withSourceFrame frame fallback = State.mapStateT (Reader.local extend)
  where
    extend UnavailableSource = UnavailableSource
    extend (SourceContext outer _) = SourceContext (outer . frame) (outer (frame fallback))

-- | Allocation-free query construction has a finite compositional Work frame
-- for each evaluated child. Declarations, nominal allocation and host operations
-- remain uncertified. This check only descends finite syntax; it does not solve
-- patterns or execute introductions. Query and callable binders are lexical.
checkpointQuerySupported :: Syntax.Expression -> Bool
checkpointQuerySupported query = expression (queryIntroductionNames query) query
  where
    expression bound node = case node of
      Syntax.Number _ -> True
      Syntax.Text _ -> True
      Syntax.Name [name] -> name `elem` bound
      Syntax.Introduce name -> name `elem` bound
      Syntax.Apply function argument -> both bound function argument
      Syntax.Associate input output ->
        let scope = localNames (Core.lower input) ++ bound
        in both scope input output
      Syntax.Guard target condition | queryCallableAssociation target ->
        case target of
          Syntax.Associate input output ->
            let scope = localNames (Core.lower input) ++ bound
            in both scope input output && expression scope condition
          _ -> False
      Syntax.Guard target condition -> both bound target condition
      Syntax.Choice members -> all (expression bound) members
      Syntax.Array members -> all (expression bound) members
      Syntax.Complete members -> all (expression bound) members
      Syntax.Collect headExpression conditions ->
        let locals = concatMap (expressionLocalNames . Core.lower) conditions
            scope = locals ++ bound
        in all (expression scope) (headExpression:conditions)
      Syntax.Not operand -> expression bound operand
      Syntax.Select operand -> expression bound operand
      _ -> False
    both bound left right = expression bound left && expression bound right

tick :: Monad m => Evaluation m ()
tick = tickFor Profile.Other

tickFor :: Monad m => Profile.Operation -> Evaluation m ()
tickFor operation = do
  state <- State.get
  let exhaustedQuota = any (<= 0) (localReductionQuotas state)
  if fuel state <= 0 || exhaustedQuota then do
    let reason = if exhaustedQuota then ExplicitEvaluationBudget else ReductionBudget
    context <- Trans.lift Reader.ask
    let source = case context of
          UnavailableSource -> Nothing
          SourceContext _ work -> Just (SavedLookup work emptyEnvironment)
    observation <- Trans.lift (Trans.lift (Trans.lift State.get))
    options <- Trans.lift (Trans.lift (Trans.lift (Trans.lift (Checkpoint reason state observation source Finished))))
    State.put state { fuel = reductionLimit options
      , diagnosticSettings = (diagnosticLimit options,diagnosticFrameLimit options)
      , traceRequested = traceRefutations options }
    tickFor operation
  else do
    Trans.lift (Trans.lift (Trans.lift (State.modify' (recordReduction operation))))
    State.put state { fuel = fuel state - 1
      , localReductionQuotas = map (subtract 1) (localReductionQuotas state) }

reject :: Monad m => String -> Evaluation m a
reject = rejectWith InvalidInput

rejectWith :: Monad m => FailureKind -> String -> Evaluation m a
rejectWith kind message = do
  state <- State.get
  let details = case kind of
        InvalidInput -> [stopDiagnostic InvalidInvocation message]
        _ -> []
  Trans.lift (Trans.lift (Except.throwE
    (EvaluationFault (InspectionFailure kind message details False) state)))

bounded :: Evaluation Identity.Identity a -> Either String a
bounded action = Identity.runIdentity (boundedWith Fresh.unavailable action)

-- | Legacy strict callers receive a resource refusal, never an empty result.
boundedWith :: Monad m => Fresh.Source m -> Evaluation m a -> m (Either String a)
boundedWith source action = fmap (either (Left . failureMessage) Right)
  (runEvaluationWith source defaultInspectionOptions action)

initialEvaluationState :: InspectionOptions -> EvaluationState
initialEvaluationState options = EvaluationState 0 Map.empty Map.empty Set.empty False (max 0 (reductionLimit options)) Set.empty Map.empty Set.empty Map.empty Map.empty Map.empty Map.empty [] [] (diagnosticLimit options,diagnosticFrameLimit options) [] False (traceRefutations options) True [] False

runEvaluationWith :: Monad m => Fresh.Source m -> InspectionOptions -> Evaluation m a
  -> m (Either InspectionFailure a)
runEvaluationWith source options action = interpretSteps (State.runStateT (Except.runExceptT (Reader.runReaderT
  (State.evalStateT action (initialEvaluationState options)) UnavailableSource)) disabledObservation)
  where
    interpretSteps step = case step of
      Finished (answer,_) -> pure (either (\(EvaluationFault failure _) -> Left failure) Right answer)
      AllocateIdentity continue -> source >>= interpretSteps . continue
      Checkpoint _ _ _ _ _ -> pure (Left resourceFailure)

resourceFailure :: InspectionFailure
resourceFailure = InspectionFailure ResourceStop
  "evaluation reduction budget exhausted; unresolved work was not executed" [] False

allocate :: Monad m => Evaluation m Value
allocate = do
  candidate <- Trans.lift (Trans.lift (Trans.lift (Trans.lift (AllocateIdentity Finished)))) >>= either reject pure
  state <- State.get
  if Set.member candidate (identities state) then rejectWith ImplementationError "UUID source repeated a nominal identity"
    else do
      State.put state { identities = Set.insert candidate (identities state) }
      pure (Symbol candidate)

-- | Compile top-level nonrecursive bindings. No handler is available here.
-- The shared budget bounds syntax traversal, matching and beta reduction,
-- including alternative exploration. Unsupported syntax is refusal, not absence.
--
-- >>> import qualified Exfol.Next.Parser as Parser
-- >>> fmap (const "prepared") (either (Left . show) prepareValue (Parser.parseProgram "example" "main = IO.done;"))
-- Right "prepared"
prepareValue :: Syntax.Program -> Either String Value
prepareValue program = Identity.runIdentity (prepareValueWith Fresh.unavailable program)

prepareValueWith :: Monad m => Fresh.Source m -> Syntax.Program -> m (Either String Value)
prepareValueWith source program = fmap (fmap snd) (prepareBindingsWith source program)

-- | One preparation pass exposes driver-selected bindings alongside main.
-- The driver registers the actual symbols from this same evaluated environment.
prepareBindingsWith :: Monad m => Fresh.Source m -> Syntax.Program -> m (Either String ([([String], [Value])], Value))
prepareBindingsWith source program = boundedWith source $ do
  environment <- bindProgram program
  mainValue <- case envLookup (Source ["main"]) environment of
    Nothing | Map.member (Source ["main"]) (pendingBindings environment) ->
      rejectStop UnsupportedNormalization "strict value-only API cannot execute pending work"
    Nothing -> reject "missing main binding"
    Just values -> concatMapM (refineStored environment) values >>= single
  pure (inspectionBindings environment, mainValue)

-- | Evaluate a query in sequential source scope, without requiring @main@ or
-- running external effect handlers. The source and query share one finite budget.
probeValues :: Syntax.Program -> Syntax.Expression -> Either String [Value]
probeValues program expression = fmap snd (Identity.runIdentity
  (probeValuesWith Fresh.unavailable program expression))

probeValuesWith :: Monad m => Fresh.Source m -> Syntax.Program -> Syntax.Expression -> m (Either String ([([String], [Value])], [Value]))
probeValuesWith source program expression = boundedWith source $ do
  environment <- bindProgram program
  (queryScope, query) <- prepareQuery environment expression
  values <- evaluate queryScope query >>= fmap List.nub . mapM materialize
  observed <- concatMapM (observeRefinements queryScope) values
  normalized <- concatMapM (normalizeContext emptyEnvironment) observed
  let bindings = inspectionBindings environment
      projected = List.nub (map (projectInScope (Map.keysSet (logicalReferences bindings))) normalized)
  pure (bindings, projected)

-- | Inspect a result-position lookup without inventing a result value. Operands
-- become cached successful leaves or finite structural continuations. Clouds,
-- association fields, guards, complements and shared complete products retain
-- pending work without claiming success or absence. Precipitation may expose
-- known alternatives together with one reconstructible whole computation.
-- Following a tail rule decreases the same finite reduction budget as ordinary
-- beta reduction. Reconstruction later visits saved finite values and does not
-- execute this lookup, replay allocation, or run an external handler.
inspectValuesWith :: Monad m => Fresh.Source m -> Syntax.Program -> Syntax.Expression
  -> m (Either String ([([String], [Value])], Inspection))
inspectValuesWith allocator program expression = fmap
  (either (Left . failureMessage) (\report -> case reportCheckpoint report of
    Just _ -> Left (failureMessage resourceFailure)
    Nothing -> Right (reportBindings report, reportInspection report)))
  (inspectValuesDetailedWith allocator defaultInspectionOptions program expression)

-- | Detailed pure inspection. Diagnostic limits affect presentation only; they
-- never consume the semantic reduction allowance.
inspectValuesDetailedWith :: Monad m => Fresh.Source m -> InspectionOptions
  -> Syntax.Program -> Syntax.Expression -> m (Either InspectionFailure InspectionReport)
inspectValuesDetailedWith allocator options program expression
  | not (validInspectionOptions options) = pure (Left invalidOptionsFailure)
  | otherwise = driveInspection allocator options (inspectionSteps disabledObservation options program expression)

inspectionAction :: Monad m => Syntax.Program -> Syntax.Expression -> Evaluation m InspectionReport
inspectionAction program expression = do
    beginPhase Profile.SourceLoading
    environment <- bindProgram program
    -- Completed dependency history is private; subsequent caller-driven proofs
    -- belong to this query, including calls into exported relations.
    State.modify (\state -> state { proofDiagnostics = [], proofDiagnosticsTruncated = False })
    let initialExpression = if null (queryIntroductionNames expression)
          then Core.lower expression else Core.Let [] expression
        initial = Deferred initialExpression environment
        supported = case program of
          Syntax.Program [] -> checkpointQuerySupported expression
          _ -> False
        sourceContext = if supported then SourceContext id initial else UnavailableSource
    State.mapStateT (Reader.local (const sourceContext)) $ do
      -- Preparation has not executed the query. Query-local introductions only
      -- allocate private logical IDs; reconstructing their scope before the body
      -- runs cannot replay observable effects or completed query evaluation.
      beginPhase Profile.QueryPreparation
      (queryScope, query) <- prepareQuery environment expression
      beginPhase Profile.QueryEvaluation
      result <- inspectTail queryScope query >>= reifyInspection
      let projection = projectInScope (Map.keysSet (logicalReferences (inspectionBindings environment)))
      normalized <- withSourceLeaf (inspectionWork result) $ case result of
        CallInspection {} -> rejectWith ImplementationError "call context escaped inspection reification"
        CompleteInspection values -> do
          expanded <- mapM materialize values >>= concatMapM (observeRefinements queryScope)
            >>= concatMapM (normalizeContext emptyEnvironment)
          pure (CompleteInspection (List.nub (map projection expanded)))
        StoppedInspection lookupValue -> pure (StoppedInspection lookupValue)
        MixedInspection values lookupValue -> do
          expanded <- mapM materialize values >>= concatMapM (observeRefinements queryScope)
            >>= concatMapM (normalizeContext emptyEnvironment)
          pure (MixedInspection (List.nub (map projection expanded)) lookupValue)
      state <- State.get
      let losses = completedBindingLosses environment
          (entryLimit,frameLimit) = diagnosticSettings state
      pure (InspectionReport (inspectionBindings environment) normalized
        (map (\diagnostic -> diagnostic { diagnosticPath = take frameLimit (diagnosticPath diagnostic) }) (take entryLimit losses))
        (length (take (entryLimit + 1) losses) > entryLimit) Nothing)

-- | Reduce a source occurrence in its original lexical scope. Only preceding
-- declarations are loaded: the binding being replaced is never an extraction
-- alias for its own result. Existing logical variables are reconstructed through
-- visible source references, rather than allocated afresh. Hidden captured IDs
-- without an extraction path stop reconstruction instead of losing correlation.
--
-- Frame traversal is finite. Evaluation, normalization and reconstruction use
-- the same bounded engine as ordinary inspection; this API executes no effects.
reduceSelectionWith :: Monad m => Fresh.Source m -> InspectionOptions
  -> [Parser.ContextFrame] -> Syntax.Expression
  -> m (Either InspectionFailure (Syntax.Expression, Bool))
reduceSelectionWith allocator options frames expression
  | not (validInspectionOptions options) = pure (Left invalidOptionsFailure)
  | not (null (queryIntroductionNames expression)) = pure (Left
      (InspectionFailure UnsupportedEvaluation
        "Core reduction retains this introduction in its enclosing source scope." [] False))
  | otherwise = runEvaluationWith allocator options $ do
      State.modify' (\state -> state { coreSelectionOnly = True })
      environment <- foldM enter emptyEnvironment frames
      -- Extraction metadata may expose known leaves of unfinished bindings.
      -- Such leaves do not prove that looking up the name returns only them.
      let bindings = [(path,values) | (Source path,values) <- envToList environment,
            Map.notMember (Source path) (pendingBindings environment)]
          references = logicalReferences bindings
          external = Set.fromList
            (concatMap (concatMap logicalIds) (envElems environment)
              ++ concatMap (concatMap logicalIds . workValues) (Map.elems (pendingBindings environment)))
      State.modify' (\state -> state
        { externalLogicalReferences = references
        , externalLogicalIdentifiers = external })
      registerBindings bindings
      (queryScope, query) <- prepareQuery environment expression
      result <- inspectTail queryScope query >>= reifyInspection
      case result of
        CallInspection {} -> rejectWith ImplementationError "call context escaped reduction reification"
        CompleteInspection values -> do
          expanded <- mapM materialize values >>= concatMapM (observeRefinements queryScope)
            >>= concatMapM (normalizeContext emptyEnvironment)
          output <- reconstructValuesInAction bindings
            (List.nub (map (projectInScope (Map.keysSet references)) expanded))
          pure (output, True)
        StoppedInspection residual -> do
          output <- reconstructLookupInAction bindings residual
          pure (output, False)
        MixedInspection _ residual -> do
          output <- reconstructLookupInAction bindings residual
          pure (output, False)
  where
    enter environment frame = case frame of
      Parser.Declarations declarations -> fst <$> bindDeclarations environment declarations
      Parser.ModuleScope _ -> pure (envInsert ModuleScope [] environment)
      Parser.PreparationScope body -> fst <$> prepareQuery environment body
      Parser.AssociationInput (Syntax.Introduce name) -> do
        -- A formal parameter is unknown, not a fresh source expression. Shadow
        -- the outer spelling exactly as the enclosing association does.
        values <- evaluateBare environment Core.Free
        pure (envInsert (Source [name]) values (envDelete (Source [name]) environment))
      Parser.CollectScope -> rejectStop UnsupportedNormalization
        "Core reduction inside a collection retains its joint scope in the original expression."
      Parser.AssociationInput _ -> rejectStop UnsupportedNormalization
        "Core reduction inside this association input pattern retains the original expression."

-- | Observe only already completed current-module declarations. An empty
-- output list proves absence; a returned empty cloud and pending work do not.
-- This traversal never enters captured dependencies or evaluates a binding.
-- Retention is bounded by the report entry budget and no proof is replayed.
completedBindingLosses :: Environment -> [InspectionDiagnostic]
completedBindingLosses environment =
  [ (stopDiagnostic ProvedMismatch ("binding " ++ name ++ " has no surviving alternatives"))
      { diagnosticCode = "binding_refuted", diagnosticPath = ["binding",name] }
  | (Source [name],[]) <- envToList environment ]

-- | Resume the exact paused computation with an additional reduction allowance.
-- The immutable continuation establishes the rollback floor; prior instructions
-- are unreachable from it and cannot be repeated by this API.
resumeInspectionWith :: Monad m => Fresh.Source m -> InspectionOptions
  -> InspectionCheckpoint -> m (Either InspectionFailure InspectionReport)
resumeInspectionWith allocator options (InspectionCheckpoint saved)
  | not (validInspectionOptions options) = pure (Left invalidOptionsFailure)
  | otherwise = driveInspection allocator options (retagSteps (saved options))

driveInspection :: Monad m => Fresh.Source m -> InspectionOptions
  -> EvaluationSteps m (Either EvaluationFault (InspectionReport, EvaluationState), Observation)
  -> m (Either InspectionFailure InspectionReport)
driveInspection allocator options step = case step of
  Finished (result,_) -> pure (case result of
    Left (EvaluationFault failure _) -> Left (limitFailureDiagnostics options failure)
    Right (report,state) -> Right (attachDiagnostics options (report
      { reportDiagnostics = reportDiagnostics report ++ reverse (proofDiagnostics state) ++ [diagnostic | (work,diagnostic) <- reverse (diagnosticEvents state)
          , liveDiagnosticWork options (reportInspection report) work]
      , reportDiagnosticsTruncated = reportDiagnosticsTruncated report || diagnosticEventsTruncated state || proofDiagnosticsTruncated state
          || any (\(work,_) -> diagnosticWorkKey 8 work == Nothing) (diagnosticEvents state) })))
  AllocateIdentity continue -> allocator >>= driveInspection allocator options . continue
  Checkpoint reason _ _ source continue -> do
    let diagnostic = stopDiagnostic reason "evaluation paused at the configured reduction limit"
        visible = take (max 0 (diagnosticLimit options)) [diagnostic]
        -- Unsupported frame families remain explicitly unavailable; never
        -- substitute an original query or the latest nested leaf for them.
        unavailable = SavedLookup (Deferred (Core.Unsupported
          (Syntax.Name ["<budget-checkpoint>"])) emptyEnvironment) emptyEnvironment
        checkpoint = InspectionCheckpoint (retagSteps . continue)
        savedSource = case source of
          Just saved -> saved
          Nothing -> unavailable
    pure (Right (InspectionReport [] (StoppedInspection savedSource) visible
      (null visible) (Just checkpoint)))

validInspectionOptions :: InspectionOptions -> Bool
validInspectionOptions options = all (>= 0)
  [reductionLimit options,diagnosticLimit options,diagnosticFrameLimit options,diagnosticTraversalLimit options]

invalidOptionsFailure :: InspectionFailure
invalidOptionsFailure = InspectionFailure InvalidInput
  "inspection limits must be nonnegative" [] False

stopDiagnostic :: StopReason -> String -> InspectionDiagnostic
stopDiagnostic reason message = InspectionDiagnostic reason code message [] [] []
  where
    code = case reason of
      ReductionBudget -> "reduction_budget"
      UnsupportedMatching -> "unsupported_matching"
      UnsupportedInverse -> "unsupported_inverse"
      UnsupportedGuard -> "unsupported_guard"
      AllocationDependency -> "allocation_dependency"
      UnresolvedApplication -> "unresolved_application"
      UnsupportedNormalization -> "unsupported_normalization"
      UnsupportedLiteralEquality -> "unsupported_literal_equality"
      ReconstructionUnavailable -> "reconstruction_unavailable"
      InvalidInvocation -> "input_error"
      ParseFailure -> "parse_error"
      ExplicitEvaluationBudget -> "quota_scope"
      ProvedMismatch -> "proved_mismatch"
      AbsentLookup -> "absent_lookup"
      InvalidOperand -> "invalid_operand"

rejectStop :: Monad m => StopReason -> String -> Evaluation m a
rejectStop reason message = do
  state <- State.get
  Trans.lift (Trans.lift (Except.throwE (EvaluationFault
    (InspectionFailure UnsupportedEvaluation message [stopDiagnostic reason message] False) state)))

-- | Diagnostic events contain bounded evidence only, never semantic contexts.
-- Recording is independent of reduction fuel and cannot refine any variable.
recordDiagnostic :: Monad m => Work -> InspectionDiagnostic -> Evaluation m ()
recordDiagnostic work diagnostic = do
  state <- State.get
  let (limit,frames) = diagnosticSettings state
      entries = diagnosticEvents state
  if length entries < limit then State.put state
    { diagnosticEvents = (work,diagnostic { diagnosticPath = take frames (diagnosticPath diagnostic) }) : entries }
  else State.put state { diagnosticEventsTruncated = True }

-- | Proof events explain eliminated alternatives, so unlike stop events they
-- survive completion. Only evidence already established by evaluation is stored;
-- recording neither reruns matching nor inspects captured environments. The
-- finite entry/frame caps bound retention independently of semantic fuel.
recordProof :: Monad m => StopReason -> String -> Evaluation m ()
recordProof reason message = do
  state <- State.get
  let (limit,frames) = diagnosticSettings state
      entries = proofDiagnostics state
      diagnostic = (stopDiagnostic reason message)
        { diagnosticPath = take frames ["application"] }
  if not (traceRequested state && proofDiagnosticsEnabled state) then pure ()
  else if length entries < limit then State.put state
    { proofDiagnostics = diagnostic : entries }
  else State.put state { proofDiagnosticsTruncated = True }

-- | Internal interface traversal and finite-domain discovery are implementation
-- plumbing, not caller branch eliminations. Suppress proof events locally while
-- retaining semantic state and live-stop evidence. This scope is saved across
-- cooperative pauses; both normal and fault exits restore the caller policy.
withoutProofDiagnostics :: Monad m => Evaluation m a -> Evaluation m a
withoutProofDiagnostics action = State.StateT $ \initial -> Reader.ReaderT $ \reader ->
  let restore state = state { proofDiagnosticsEnabled = proofDiagnosticsEnabled initial }
  in Except.catchE
    (fmap (\(answer,state) -> (answer,restore state))
      (Reader.runReaderT (State.runStateT action (initial { proofDiagnosticsEnabled = False })) reader))
    (\(EvaluationFault failure state) -> Except.throwE (EvaluationFault failure (restore state)))

limitFailureDiagnostics :: InspectionOptions -> InspectionFailure -> InspectionFailure
limitFailureDiagnostics options failure = failure
  { failureDiagnostics = take limit (failureDiagnostics failure)
  , failureDiagnosticsTruncated = failureDiagnosticsTruncated failure
      || length (take (limit + 1) (failureDiagnostics failure)) > limit }
  where limit = diagnosticLimit options

-- | A typed semantic attempt retains its consumed budget and fresh-name supply.
-- Only capability stops are caught; invalid input and invariant failures remain
-- failures. Callers must establish that no external nominal allocation can be
-- hidden inside a replayable semantic Work node.
attemptUnsupported :: Monad m => Evaluation m a -> Evaluation m (Either InspectionFailure a)
attemptUnsupported action = State.StateT $ \initial -> Reader.ReaderT $ \reader ->
  Except.catchE
    (fmap (\(answer,state) -> (Right answer,state))
      (Reader.runReaderT (State.runStateT action initial) reader))
    (\fault@(EvaluationFault failure state) ->
      if failureKind failure == UnsupportedEvaluation then pure (Left failure,state)
      else Except.throwE fault)

-- | A stop event belongs to a live explicit continuation, not to the history
-- of a captured module. Completed results discard stop events. The bounded
-- structural search never enters captured environments or private caches.
liveDiagnosticWork :: InspectionOptions -> Inspection -> Work -> Bool
liveDiagnosticWork options result needle = case result of
  CallInspection _ target -> liveDiagnosticWork options target needle
  CompleteInspection _ -> False
  StoppedInspection (SavedLookup work _) -> contains (diagnosticFrameLimit options) work
  MixedInspection _ (SavedLookup work _) -> contains (diagnosticFrameLimit options) work
  where
    key = diagnosticWorkKey 8 needle
    contains depth work = fst (search (diagnosticTraversalLimit options) depth work)
    search allowance depth work
      | allowance <= 0 = (False,0)
      | Just candidate <- diagnosticWorkKey 8 work, Just expected <- key,
        candidate == expected = (True,allowance - 1)
      | depth <= 0 = (False,allowance - 1)
      | otherwise = descend (allowance - 1) (children work)
      where
        descend remaining [] = (False,remaining)
        descend remaining (child:rest) = case search remaining (depth - 1) child of
          (True,next) -> (True,next)
          (False,next) -> descend next rest
    children work = case work of
      StrictOperands operands target -> concatMap (\(proof,snapshot) -> [proof,snapshot]) operands ++ [target]
      Application f x -> [f,x]
      Alternatives members -> members
      ConstructCloud members -> members
      ConstructRow keyWork output -> [keyWork,output]
      Precipitation target -> [target]
      Complement target -> [target]
      Guarded target condition -> [target,condition]
      Scoped _ target -> [target]
      BindingOccurrence _ _ target -> [target]
      Shared bindings _ _ -> map snd bindings
      _ -> []

-- | A bounded diagnostic identity never follows lexical environments, rule
-- captures, proof contexts or completion caches. Unknown identities are omitted
-- rather than guessed equal. This is presentation metadata, not value equality.
diagnosticWorkKey :: Int -> Work -> Maybe LiteralTree
diagnosticWorkKey depth work
  | depth <= 0 = Nothing
  | otherwise = case work of
      Evaluated value -> valueKey depth value
      Application f x -> LiteralTree "application" <$> mapM (diagnosticWorkKey (depth - 1)) [f,x]
      Precipitation target -> unary "precipitation" target
      Complement target -> unary "complement" target
      ConstructRow key output -> LiteralTree "row" <$> mapM (diagnosticWorkKey (depth - 1)) [key,output]
      BindingOccurrence origin _ _ -> Just (LiteralTree ("occurrence:" ++ show origin) [])
      _ -> Nothing
  where
    unary tag target = LiteralTree tag . pure <$> diagnosticWorkKey (depth - 1) target
    valueKey remaining value = case value of
      Logical identifier -> Just (LiteralTree ("logical:" ++ show identifier) [])
      Symbol identifier -> Just (LiteralTree ("symbol:" ++ UUID.toString identifier) [])
      IntegerValue number | abs number <= 18446744073709551615 ->
        Just (LiteralTree ("integer:" ++ show number) [])
      StringValue text | length (take 81 text) <= 80 -> Just (LiteralTree ("text:" ++ text) [])
      Row key output | remaining > 1 -> LiteralTree "row" <$> mapM (valueKey (remaining - 1)) [key,output]
      Cloud [] -> Just (LiteralTree "cloud" [])
      _ -> Nothing

-- | Presentation walks only a finite saved Work tree. Taking one extra entry
-- reports truncation, and the configured frame limit also bounds traversal depth.
-- It performs no evaluation and does not consume semantic reduction fuel.
attachDiagnostics :: InspectionOptions -> InspectionReport -> InspectionReport
attachDiagnostics options report = report
  { reportDiagnostics = take limit [diagnostic | Just diagnostic <- sampled]
  , reportDiagnosticsTruncated = reportDiagnosticsTruncated report || any cutoff sampled || length sampled > limit }
  where
    limit = diagnosticLimit options
    sampled = take (limit + 1) entries
    cutoff Nothing = True
    cutoff _ = False
    nodes = outcomeNodes (reportInspection report)
    outcomeNodes (CallInspection _ result) = outcomeNodes result
    outcomeNodes result = case result of
      CompleteInspection _ -> []
      StoppedInspection (SavedLookup work _) -> walk [] work
      MixedInspection _ (SavedLookup work _) -> walk [] work
    visited = take (diagnosticTraversalLimit options + 1) nodes
    traversalCut = length visited > diagnosticTraversalLimit options
    entries = map Just (reportDiagnostics report) ++
      concatMap describe (take (diagnosticTraversalLimit options) visited)
      ++ [Nothing | traversalCut]
    walk path work
      | length path > diagnosticFrameLimit options = [(path,Nothing)]
      | otherwise = (path,Just work) : concatMap (walk (path ++ ["continuation"])) (children work)
    children work = case work of
      StrictOperands operands target -> concatMap (\(proof,snapshot) -> [proof,snapshot]) operands ++ [target]
      Application f x -> [f,x]
      Guarded target condition -> [condition,target]
      Alternatives members -> members
      ConstructCloud members -> members
      ConstructRow key value -> [key,value]
      Precipitation value -> [value]
      Complement value -> [value]
      Scoped _ value -> [value]
      BindingOccurrence _ _ value -> [value]
      Shared bindings _ _ -> map snd bindings
      _ -> []
    describe (_,Nothing) = [Nothing]
    describe (path,Just work) = case work of
      Application {} -> [entry path UnresolvedApplication "application remains unresolved"]
      Guarded {} -> [entry path UnsupportedGuard "guard remains unresolved"]
      Deferred {} -> [entry path UnsupportedMatching "expression requires further relational reasoning"]
      ModuleExports {} -> [entry path UnsupportedNormalization "module exports remain unresolved"]
      _ -> []
    entry path reason message = Just ((stopDiagnostic reason message) { diagnosticPath = path })

-- | Introductions in the submitted expression belong to a fresh query scope,
-- rather than an association pattern. Allocate each once before evaluation so
-- references in separate alternatives retain identity. Association/module and
-- quotation boundaries remain untouched; annotation arguments are inert.
-- Both traversals descend finite syntax, and allocation is bounded by the finite
-- number of introductions. Source bindings are immutable and are returned to
-- reconstruction separately, so query-local spellings never become assumed
-- extraction-scope names.
-- | Expression-local introductions stop at callable, module and local
-- declaration boundaries. Keep this pure discovery aligned with prepareQuery;
-- source reconstruction uses the names without allocating their values.
queryIntroductionNames :: Syntax.Expression -> [String]
queryIntroductionNames node = case node of
  Syntax.Introduce name -> [name]
  Syntax.Collect {} -> []
  Syntax.Array fields -> concatMap queryIntroductionNames fields
  Syntax.Complete fields -> concatMap queryIntroductionNames fields
  Syntax.Choice members -> concatMap queryIntroductionNames members
  Syntax.Apply function argument -> children function argument
  Syntax.Associate _ _ | queryCallableAssociation node -> []
  Syntax.Associate input output -> children input output
  Syntax.Guard target _ | queryCallableAssociation target -> []
  Syntax.Guard target condition -> children target condition
  Syntax.Not condition -> queryIntroductionNames condition
  Syntax.Select operand -> queryIntroductionNames operand
  Syntax.Import _ target -> queryIntroductionNames target
  Syntax.Annotated _ target -> queryIntroductionNames target
  _ -> []
  where
    children left right = queryIntroductionNames left ++ queryIntroductionNames right

-- Only a callable association owns binders. Closed-key association data keeps
-- its enclosing expression's query-local introductions.
queryCallableAssociation :: Syntax.Expression -> Bool
queryCallableAssociation expression = case expression of
  Syntax.Associate input _ -> binds (Core.lower input)
  Syntax.Annotated _ target -> queryCallableAssociation target
  _ -> False

prepareQuery :: Monad m => Environment -> Syntax.Expression -> Evaluation m (Environment, Core.Expression)
prepareQuery environment expression = do
  (rewritten, introductions) <- visit expression
  scope <- foldM introduce environment introductions
  pure (scope, Core.lower rewritten)
  where
    introduce :: Monad n => Environment -> String -> Evaluation n Environment
    introduce scope name
      | envMember (Source [name]) scope = reject ("parameter would shadow an existing name: " ++ name)
      | otherwise = do
          values <- evaluateBare scope Core.Free
          pure (envInsert (Source [name]) values scope)
    visit :: Monad n => Syntax.Expression -> Evaluation n (Syntax.Expression, [String])
    visit node = do
      tick
      case node of
        Syntax.Introduce name -> pure (Syntax.Name [name], [name])
        Syntax.Collect {} -> pure (node, [])
        Syntax.Array fields -> children Syntax.Array fields
        Syntax.Complete fields -> children Syntax.Complete fields
        Syntax.Choice members -> children Syntax.Choice members
        Syntax.Apply function argument -> binary Syntax.Apply function argument
        Syntax.Associate _ _ | queryCallableAssociation node -> pure (node, [])
        Syntax.Associate input output -> binary Syntax.Associate input output
        Syntax.Guard target _ | queryCallableAssociation target -> pure (node, [])
        Syntax.Guard target condition -> binary Syntax.Guard target condition
        Syntax.Not condition -> unary Syntax.Not condition
        Syntax.Select operand -> unary Syntax.Select operand
        Syntax.Import fresh target -> unary (Syntax.Import fresh) target
        Syntax.Annotated annotations target -> unary (Syntax.Annotated annotations) target
        _ -> pure (node, [])
    children :: Monad n => ([Syntax.Expression] -> Syntax.Expression) -> [Syntax.Expression]
      -> Evaluation n (Syntax.Expression, [String])
    children constructor nodes = do
      results <- mapM visit nodes
      pure (constructor (map fst results), concatMap snd results)
    unary :: Monad n => (Syntax.Expression -> Syntax.Expression) -> Syntax.Expression
      -> Evaluation n (Syntax.Expression, [String])
    unary constructor node = do
      (rewritten,names) <- visit node
      pure (constructor rewritten,names)
    binary :: Monad n => (Syntax.Expression -> Syntax.Expression -> Syntax.Expression)
      -> Syntax.Expression -> Syntax.Expression -> Evaluation n (Syntax.Expression, [String])
    binary constructor left right = do
      (first,firstNames) <- visit left
      (second,secondNames) <- visit right
      pure (constructor first second, firstNames ++ secondNames)

-- | Inspect once while retaining the evaluated semantic operand. The work is
-- immutable evidence of constructor and contribution boundaries, not a second
-- execution plan for an already invoked callable. In particular applications
-- retain their computed result, and names retain their stored contribution
-- before observation can erase a refuted conditional owner.
inspectTail :: Monad m => Environment -> Core.Expression -> Evaluation m Inspection
inspectTail environment expression = do
  (proof,result) <- inspectOperand environment expression
  pure (setInspectionProducer (ProducerEvidence proof) result)

inspectOperand :: Monad m => Environment -> Core.Expression -> Evaluation m (Work,Inspection)
inspectOperand environment expression = case envLookup Required environment of
  Nothing -> inspectOperandBare environment expression
  Just [] -> pure (Alternatives [],CompleteInspection [])
  Just contexts -> do
    let lexical = envDelete Required environment
    allocating <- mayAllocate lexical expression
    if allocating && length contexts > 1 then do
      values <- evaluate environment expression
      let result = CompleteInspection values
      pure (inspectionWork result,result)
    else inspectOperandAlternatives
      [(Guarded (Deferred expression lexical) (Evaluated context), do
        admitted <- admit lexical context
        scopes <- mapM refreshBindings admitted
        inspectOperandAlternatives
          [(scopedWork scope (Deferred expression scope),
            withSourceFrame (Scoped scope) (Deferred expression scope) $ do
              (work,result) <- inspectOperandBare scope expression
              attached <- attachInspection scope result
              pure (scopedWork scope work,attached)) | scope <- scopes])
      | context <- contexts]

-- Every child executes once. Completed alternatives retain their cached work
-- even when their result set is empty; future alternatives remain deferred.
inspectOperandAlternatives :: Monad m => [(Work,Evaluation m (Work,Inspection))]
  -> Evaluation m (Work,Inspection)
inspectOperandAlternatives = go []
  where
    go completed [] = do
      result <- combineInspection (map snd completed)
      pure (alternativeWork (map fst completed),result)
    go completed ((fallback,action):remaining) = do
      let frame hole = Alternatives (map (inspectionWork . snd) completed ++ [hole] ++ map fst remaining)
      result <- withSourceFrame frame fallback action
      go (completed ++ [result]) remaining

-- | Allocation fallback executes once. Only exact evidence already carried
-- by its returned contribution becomes an independent positive requirement;
-- ordinary strict matching scopes remain uncertified.
strictProducedInspection :: Monad m => [Value] -> Evaluation m Inspection
strictProducedInspection values = inspectSourceAlternatives
  [(Evaluated value, do
    worlds <- requirementWorlds (producedFacts value)
    withCallWorlds worlds (CompleteInspection [value])) | value <- values]

inspectOperandBare :: Monad m => Environment -> Core.Expression -> Evaluation m (Work,Inspection)
inspectOperandBare environment expression = withSourceLeaf (Deferred expression environment) $ do
  tick
  let completed action = do
        result <- action
        pure (producerWork result,result)
      binding key = do
        let work = bindingWork environment key
            -- An immutable capture can currently have no outputs while its
            -- completed producer still identifies the refuted logical operand.
            -- Retain that raw evidence; its consumer decides the role. Merely
            -- reading a conditional binding must not impose its existence.
            proof = case (envLookup key environment,Map.lookup key (bindingOrigins environment)) of
              (Just [],Just origin)
                | Just original <- Map.lookup origin (completedBindings environment)
                , not (null original)
                , all (availabilityRestricted . Evaluated) original ->
                    alternativeWork (map Evaluated original)
              _ -> work
        result <- inspectBinding environment key
        pure (proof,result)
  case expression of
    Core.Collect headExpression conditions -> completed $ do
      result <- attemptUnsupported (evaluateCollect environment headExpression conditions)
      case result of
        Right values -> pure (CompleteInspection values)
        Left failure -> do
          let work = Deferred expression environment
          mapM_ (recordDiagnostic work) (failureDiagnostics failure)
          pure (StoppedInspection (SavedLookup work emptyEnvironment))
    Core.Local identifier | Map.member (Generated identifier) (pendingBindings environment) ->
      binding (Generated identifier)
    Core.Name name | envMember (Source name) environment -> binding (Source name)
    Core.Name (root:members@(_:_)) | envMember (Source [root]) environment -> completed $
      inspectBinding environment (Source [root]) >>= inspectMembers environment members
    Core.Let declarations body -> do
      (scope, _) <- bindDeclarations environment declarations
      (bodyScope, target) <- prepareQuery scope body
      (work,result) <- inspectOperand bodyScope target
      refined <- mapKnownInspection (refineStored bodyScope) result
      pure (scopedWork (contextEnvironment bodyScope) work,refined)
    Core.Module name declarations -> completed $ do
      (scope, exports) <- bindDeclarations (envInsert ModuleScope [] environment) declarations
      let keys = declarationKeys declarations
      if moduleUnfinished keys scope
        then pure (StoppedInspection (SavedLookup (ModuleExports ModuleBoundary name keys scope) emptyEnvironment))
        else pure (CompleteInspection [Sealed (Cloud (List.nub exports))])
    Core.Import fresh target -> completed $ do
      if envMember ModuleScope environment then pure () else reject "import requires an enclosing module boundary"
      if fresh then reject "generative import requires nominal ownership support" else do
        result <- inspectTail environment target
        importInspection result
    Core.Apply function argument -> do
      allocating <- case envLookup Required environment of
        Just contexts | length contexts > 1 -> mayAllocate (envDelete Required environment) expression
        _ -> pure False
      if allocating then completed (evaluate environment expression >>= strictProducedInspection) else do
        let futureFunction = Deferred function environment
            futureArgument = Deferred argument environment
        (functionWork,functions) <- withSourceFrame (\hole -> Application hole futureArgument) futureFunction
          (inspectOperand environment function)
        (argumentWork,arguments) <- withSourceFrame (Application (inspectionWork functions)) futureArgument
          (inspectOperand environment argument)
        result <- withSourceLeaf (Application (inspectionWork functions) (inspectionWork arguments))
          (inspectApplication functions arguments)
        pure (applicationProducer functionWork functions argumentWork arguments result,result)
    Core.Guard {} | Just (input, _) <- guardedAssociation expression, binds input ->
      completed (CompleteInspection <$> constructGuardedRule environment expression)
    Core.Guard target condition -> do
      let targetWork = Deferred target environment
          conditionWork = Deferred condition environment
      (predicate,raw) <- withSourceFrame (Guarded targetWork) conditionWork
        (inspectOperand environment condition)
      admitted <- reifyInspection raw
      withSourceLeaf (Guarded targetWork (inspectionWork admitted)) $ do
        (work,result) <- case admitted of
          CompleteInspection values -> inspectGuardOperand environment target values
          _ -> do
            deferred <- suspendAllocations environment target
            outcome <- inspectPendingGuard environment deferred admitted
            pure (inspectionWork outcome,outcome)
        reified <- reifyInspection result
        pure (Guarded work predicate,reified)
    Core.Share identifier computation body -> do
      (proof,result) <- withSourceFrame (\hole -> Shared [(identifier,hole)] body environment)
        (Deferred computation environment) (inspectOperand environment computation)
      outcome <- mapCallInspection (\outcome -> case outcome of
        CompleteInspection values -> inspectTail (envInsert (Generated identifier) values environment) body
        _ -> inspectSharing environment [(identifier,inspectionWork outcome)] body) result
      let evidence = StrictOperands
            [(proof,Evaluated (Cloud [])),(producerWork outcome,Evaluated (Cloud []))]
            (inspectionWork outcome)
      pure (evidence,setInspectionProducer (ProducerEvidence evidence) outcome)
    Core.Choice members -> do
      membersWithWork <- inspectCloudOperands environment [] members
      let work = ConstructCloud (map fst membersWithWork)
          operands = map (inspectionWork . snd) membersWithWork
      result <- withSourceLeaf (ConstructCloud operands) (constructCloud operands)
      pure (work,result)
    Core.Associate input output | not (binds input) -> do
      let futureKey = Deferred input environment
          futureValue = Deferred output environment
      (keyWork,keys) <- withSourceFrame (\hole -> ConstructRow hole futureValue) futureKey
        (inspectOperand environment input)
      (valueWork,values) <- withSourceFrame (ConstructRow (inspectionWork keys)) futureValue
        (inspectOperand environment output)
      let work = ConstructRow keyWork valueWork
      result <- withSourceLeaf (ConstructRow (inspectionWork keys) (inspectionWork values)) (inspectRow keys values)
      pure (work,result)
    Core.Select operand -> do
      (work,result) <- withSourceFrame Precipitation (Deferred operand environment)
        (inspectOperand environment operand)
      outcome <- withSourceLeaf (Precipitation (inspectionWork result)) (inspectPrecipitation result)
      pure (Precipitation work,outcome)
    Core.Not condition -> completed (inspectNegation environment condition)
    _ -> completed (CompleteInspection <$> evaluate environment expression)


-- | Certify only a direct, unconditional leaf comparison. This certificate is
-- transient: the already evaluated operands are examined immediately before
-- application, and never inferred from necessary facts on its output. Envelopes,
-- pending work, alternative operands and compound values cannot establish the
-- equivalence needed by negation. In particular an ambient solved operand is
-- not mistaken for an independent literal comparison.
--
-- Both application operands execute exactly once using the ordinary source
-- frames. The ordinary application and complement still decide all outcomes;
-- certification merely preserves their original raw disequality for a later
-- explicit guard owner. Recognition descends no syntax or captures and allocates
-- nothing, so it adds only constant finite work to the existing budgeted path.
inspectNegation :: Monad m => Environment -> Core.Expression -> Evaluation m Inspection
inspectNegation environment condition = do
  -- Preserve the existing shared-allocation boundary of Core.Apply. That path
  -- uses strict evaluation and is deliberately outside this certificate slice.
  allocating <- case envLookup Required environment of
    Just contexts | length contexts > 1 -> mayAllocate (envDelete Required environment) condition
    _ -> pure False
  if allocating then uncertified else inspectDirect
  where
    uncertified = do
      (proof,result) <- withSourceFrame Complement (Deferred condition environment)
        (inspectOperand environment condition)
      withSourceLeaf (Complement (inspectionWork result))
        (inspectComplement proof environment result)
    inspectDirect = case condition of
      Core.Apply function argument -> do
        let futureFunction = Deferred function environment
            futureArgument = Deferred argument environment
        (functionProof,functions) <- withSourceFrame (\hole -> Complement (Application hole futureArgument))
          futureFunction (inspectOperand environment function)
        (argumentProof,arguments) <- withSourceFrame (Complement . Application (inspectionWork functions))
          futureArgument (inspectOperand environment argument)
        let application = Application (inspectionWork functions) (inspectionWork arguments)
            certificate = exactLeafComparison functions arguments
        result <- withSourceFrame Complement application (inspectApplication functions arguments)
        let reusableOperand = case certificate of
              Just _ -> application
              Nothing -> inspectionWork result
        withSourceLeaf (Complement reusableOperand) $ do
          let proof = applicationProducer functionProof functions argumentProof arguments result
          negated <- inspectComplement proof environment result
          case certificate of
            Just (left,right) -> retainProduced [NegativeEquation left right] negated
            Nothing -> pure negated
      _ -> uncertified

-- Saved exact comparisons use the same transient boundary. Only their resolved
-- operand work resumes; the original source computation and effects are absent.
inspectNegationWork :: Monad m => Environment -> Work -> Evaluation m Inspection
inspectNegationWork scope condition = case condition of
  Application function argument -> do
    let futureFunction = scopedWork scope function
        futureArgument = scopedWork scope argument
    functions <- withSourceFrame (\hole -> Complement (Application hole futureArgument))
      futureFunction (resumeWork scope function)
    arguments <- withSourceFrame (Complement . Application (inspectionWork functions))
      futureArgument (resumeWork scope argument)
    let application = Application (inspectionWork functions) (inspectionWork arguments)
        certificate = exactLeafComparison functions arguments
    result <- withSourceFrame Complement application (inspectApplication functions arguments)
    let reusableOperand = case certificate of
          Just _ -> application
          Nothing -> inspectionWork result
    withSourceLeaf (Complement reusableOperand) $ do
      let proof = applicationProducer function functions argument arguments result
      negated <- inspectComplement proof scope result
      case certificate of
        Just (left,right) -> retainProduced [NegativeEquation left right] negated
        Nothing -> pure negated
  _ -> do
    result <- withSourceFrame Complement (scopedWork scope condition) (resumeWork scope condition)
    withSourceLeaf (Complement (inspectionWork result))
      (inspectComplement condition scope result)

exactLeafComparison :: Inspection -> Inspection -> Maybe (Value,Value)
exactLeafComparison functions arguments = do
  [Row key output] <- unconditional functions
  [actual] <- unconditional arguments
  if leaf key && leaf actual && successful output
    then Just (key,actual) else Nothing
  where
    unconditional (CompleteInspection values) = Just values
    unconditional (CallInspection worlds result)
      | all (== Cloud []) worlds && not (null worlds) = unconditional result
    unconditional _ = Nothing
    leaf Logical {} = True
    leaf IntegerValue {} = True
    leaf StringValue {} = True
    leaf Symbol {} = True
    leaf _ = False
    successful (Cloud []) = True
    successful IntegerValue {} = True
    successful StringValue {} = True
    successful Symbol {} = True
    successful _ = False


-- | Completed cloud members remain in the enclosing constructor while the next
-- member runs. Each step consumes one syntax node; no member is re-evaluated to
-- build its frame, and completed empty alternatives stay distinct from clouds.
inspectCloudOperands :: Monad m => Environment -> [(Work,Inspection)] -> [Core.Expression]
  -> Evaluation m [(Work,Inspection)]
inspectCloudOperands _ completed [] = pure completed
inspectCloudOperands environment completed (member:remaining) = do
  let future = map (`Deferred` environment) remaining
      current = Deferred member environment
  result <- withSourceFrame (\hole -> ConstructCloud
    (map (inspectionWork . snd) completed ++ [hole] ++ future)) current
    (inspectOperand environment member)
  inspectCloudOperands environment (completed ++ [result]) remaining


-- | Keep every alternative while a child replaces the active source leaf.
-- Completed branches are immutable semantic work; future branches retain their
-- own scopes. Traversal consumes a finite list and never reruns a child action.
inspectSourceAlternatives :: Monad m => [(Work, Evaluation m Inspection)] -> Evaluation m Inspection
inspectSourceAlternatives = go []
  where
    go completed [] = combineInspection completed
    go completed ((fallback,action):remaining) = do
      let frame hole = Alternatives (map inspectionWork completed ++ [hole] ++ map fst remaining)
      result <- withSourceFrame frame fallback action
      go (completed ++ [result]) remaining


-- | Give future nominal constructions a stable execution occurrence before a
-- guard suspends them. Refinement can move facts between saved environments and
-- syntax; that must not replay an allocation which already succeeded in another
-- result of the same binding. Private elaborator references keep allocation
-- identity separate from world-sensitive result memoization.
--
-- The traversal is finite and does not enter association binder bodies or module
-- declarations: those create new activations when invoked or instantiated. IDs
-- are negative to remain disjoint from the nonnegative IDs emitted by Core.lower.
-- Their pending occurrences use the ordinary whole-context freshening machinery.
suspendAllocations :: Monad m => Environment -> Core.Expression -> Evaluation m Work
suspendAllocations captured expression = do
  (lowered, scope) <- visit captured expression
  pure (Deferred lowered scope)
  where
    visit scope node = case node of
      Core.New -> do
        state <- State.get
        let origin = nextLogical state
            identifier = negate (origin + 1)
            key = Generated identifier
        State.put state { nextLogical = origin + 1 }
        pure (Core.Local identifier, envPending key
          (BindingOccurrence origin [] (Deferred Core.New emptyEnvironment)) scope)
      Core.Associate input _ | binds input -> pure (node,scope)
      Core.Guard {} | Just (input, _) <- guardedAssociation node, binds input -> pure (node,scope)
      Core.Associate input output -> binary Core.Associate scope input output
      Core.Apply function argument -> binary Core.Apply scope function argument
      Core.Guard target condition -> binary Core.Guard scope target condition
      Core.Share identifier computation body -> binary (Core.Share identifier) scope computation body
      Core.Choice members -> do
        (reversed, next) <- foldM (\(values,current) member -> do
          (value,updated) <- visit current member
          pure (value:values,updated)) ([],scope) members
        pure (Core.Choice (reverse reversed),next)
      Core.Select target -> unary Core.Select scope target
      Core.Not target -> unary Core.Not scope target
      Core.Import fresh target -> unary (Core.Import fresh) scope target
      _ -> pure (node,scope)
    unary constructor scope target = do
      (updated,next) <- visit scope target
      pure (constructor updated,next)
    binary constructor scope left right = do
      (first,next) <- visit scope left
      (second,final) <- visit next right
      pure (constructor first second,final)


-- | A pending binding is specialized against the caller's immutable refinement
-- records. No source definition is replayed: only saved finite Work is resumed.
inspectBinding :: Monad m => Environment -> Key -> Evaluation m Inspection
inspectBinding environment key = case Map.lookup key (pendingBindings environment) of
  Just work -> specializeWork environment work
  Nothing -> case envLookup key environment of
    Just values -> do
      refined <- concatMapM (refineStored environment) values
      mapM (retainCallableWork environment) refined >>= combineInspection
    Nothing -> pure (CompleteInspection [])

-- | Retain the finite declaration context of an already existing operand.
-- Pending declarations restrict a callee's possibilities without asserting that
-- the lookup has an output. In particular, an empty relation is callable.
retainCallableWork :: Monad m => Environment -> Value -> Evaluation m Inspection
retainCallableWork environment value = pure (CompleteInspection
  [withApplicationContexts (callableContext environment value) value])

callableContext :: Environment -> Value -> [Work]
callableContext _ ContextualValue {} = []
callableContext environment (Solved _ value) = callableContext environment value
callableContext environment (Restricted _ value) = callableContext environment value
callableContext environment value =
  let identifiers = case bare value of Logical identifier -> [identifier]; _ -> []
      pending = applicationContexts environment
        ++ [work | (Source _,work) <- Map.toList (pendingBindings environment)]
  in List.nub [work | work <- pending,
    any (`elem` identifiers) (concatMap logicalIds (necessaryCallableOperands emptyEnvironment work))]

-- Conditional contributions cannot establish a necessary operand restriction.
-- Alternative branches contribute only their common obligations; this never
-- unions independent possibilities into an invented callable value.
necessaryCallableOperands :: Environment -> Work -> [Value]
necessaryCallableOperands scope work = case work of
  BindingOccurrence _ _ target -> necessaryCallableOperands scope target
  Scoped captured target -> necessaryCallableOperands (envUnion scope captured) target
  Application (Evaluated function) _ -> [resolve scope (bare function)]
  Alternatives (first:rest) -> foldl List.intersect
    (necessaryCallableOperands scope first) (map (necessaryCallableOperands scope) rest)
  _ -> []

applicationContexts :: Environment -> [Work]
applicationContexts scope = case Map.lookup ApplicationContexts (pendingBindings scope) of
  Just (ConstructCloud contexts) -> contexts
  _ -> []

withApplicationContexts :: [Work] -> Value -> Value
withApplicationContexts [] value = value
withApplicationContexts contexts (ContextualValue prior value) =
  ContextualValue (List.nub (contexts ++ prior)) value
withApplicationContexts contexts value = ContextualValue contexts value

-- Derived from retained work, never a chosen callable representation or an
-- assertion that a pending lookup has an output. Classification visits finite
-- saved syntax and uses the same mandatory budget as ordinary unification.
noncallableOperand :: Value -> Bool
noncallableOperand value = case bare value of
  Symbol {} -> True
  StringValue {} -> True
  IntegerValue {} -> True
  _ -> False

unresolvedOperand :: Value -> Bool
unresolvedOperand value = case bare value of Logical {} -> True; _ -> False

remainingApplicationContexts :: Environment -> [Work]
remainingApplicationContexts scope =
  [resolveWork scope work | work <- applicationContexts scope,
    any unresolvedOperand (necessaryCallableOperands scope work)]

specializeWork :: Monad m => Environment -> Work -> Evaluation m Inspection
specializeWork environment occurrence@(BindingOccurrence origin support work) = case Map.lookup origin (completedBindings environment) of
  Just values -> CompleteInspection <$> concatMapM (refineStored environment) values
  Nothing -> case work of
    ModuleExports {} -> specializeWork environment work >>= retainOccurrence origin support
    _ -> do
      worlds <- specializationWorlds environment work
      mapM (\scope -> resumeWork scope occurrence) worlds >>= combineInspection

specializeWork environment (ModuleExports boundary name keys captured) =
  resumeModule boundary name keys (envUnion (contextEnvironment environment) captured)
specializeWork environment work = do
  worlds <- specializationWorlds environment work
  mapM (\scope -> resumeWork scope work) worlds >>= combineInspection

-- Negative checkpoints admit their independently required operand worlds before
-- inspecting conditional outputs. This is distinct from reconstruction's full
-- value traversal: an output-owned condition cannot erase a saved negation
-- before its role-aware consumer runs. Caller context remains the rollback floor.
specializationWorlds :: Monad m => Environment -> Work -> Evaluation m [Environment]
specializationWorlds environment work = case negativeOperand work of
  Just (captured,operand) -> do
    roots <- foldM (\worlds saved -> concatMapM (`admitSaved` saved) worlds)
      [contextEnvironment environment] captured
    concatMapM (\root -> strictWorlds root (strictPrerequisites operand)) roots
  Nothing -> concatMap contextsPure <$> refineContexts (contextEnvironment environment)
    (refinementEntries environment) (Cloud (workValues work))
  where
    negativeOperand (BindingOccurrence _ _ target) = negativeOperand target
    negativeOperand (Scoped captured target) = do
      (inner,operand) <- negativeOperand target
      pure (captured : inner,operand)
    negativeOperand (Complement operand) = Just ([],operand)
    negativeOperand _ = Nothing

contextEnvironment :: Environment -> Environment
contextEnvironment = envFilter (\key _ -> case key of
  Source _ -> False
  Generated _ -> False
  ModuleScope -> False
  SpreadExports -> False
  NamespaceDefinition _ -> False
  _ -> True)


-- Direct branch facts specialize data before export; their restrictions must
-- not make unrelated exports conditional. Directed requirements remain available
-- and are applied only to contributions with matching support.
withoutDirectContext :: Environment -> Environment
withoutDirectContext = envFilter (\key _ -> case key of
  LogicalBinding _ -> False
  Conditions -> False
  Required -> False
  _ -> True)

inspectMembers :: Monad m => Environment -> [String] -> Inspection -> Evaluation m Inspection
inspectMembers _ [] result = pure result
inspectMembers environment (member:members) (StoppedInspection (SavedLookup (BindingOccurrence _ _ work) scope)) =
  inspectMembers environment (member:members) (StoppedInspection (SavedLookup work scope))
inspectMembers environment (member:members) result = do
  selected <- withoutProofDiagnostics $ case result of
    StoppedInspection (SavedLookup work@ModuleExports {} scope) ->
      demandRelation (envUnion (contextEnvironment environment) (contextEnvironment scope))
        work (StringValue member)
    CompleteInspection values -> sequence
      [inspectApply value (StringValue member) | value <- values] >>= combineInspection
    _ -> inspectApplication result (CompleteInspection [StringValue member])
  inspectMembers environment members selected

-- Export-only spreads share the module context but never enter lexical Source
-- bindings. Their finite interface outputs are stored intact, including rules
-- and non-string keys, and are flattened only when the module is completed.
-- Established module refinements constrain a returned value jointly. Keep
-- that proof outside its export association while normalizing nested data in
-- the admitted world; distributing it into each data field would admit an
-- unintended empty/partial relation when the hidden variable violates it.
-- Sealed interfaces retain independent export boundaries. If there is no
-- admissible world, ordinary branchwise refinement still preserves independent
-- contributions instead of making the whole enclosing module disappear.
refineExport :: Monad m => Environment -> Value -> Evaluation m [Value]
refineExport environment value = case value of
  ProducedEvidence facts target -> map (producedEvidence facts) <$> refineExport environment target
  OwnedGuard facts target -> map (ownedGuard facts) <$> refineExport environment target
  Row key (Sealed (Cloud members)) | null (logicalIds key) -> do
    retained <- concatMapM (refineExport environment) members
    pure [Row key (Sealed (Cloud (List.nub retained)))]
  _ -> do
    let identifiers = logicalIds value
        relevant = [(ids,contexts) | (ids,contexts) <- refinementEntries environment,
          any (`elem` identifiers) ids]
    if null relevant then refineStored environment value else do
      worlds <- refineContexts environment relevant value
      if null worlds then refineStored environment value
        else concatMapM (normalizeContext emptyEnvironment) worlds

moduleUnfinished :: [String] -> Environment -> Bool
moduleUnfinished keys scope = any (\key -> Map.member key (pendingBindings scope))
  (SpreadExports : map (Source . pure) keys)

interfaceMembers :: Monad m => Value -> Evaluation m [Value]
interfaceMembers value = case value of
  guarded@RuleGuard {} -> pure [guarded]
  ProducedEvidence facts interface -> map (producedEvidence facts) <$> interfaceMembers interface
  OwnedGuard facts interface -> map (ownedGuard facts) <$> interfaceMembers interface
  row@Row {} -> pure [row]
  rule@Rule {} -> pure [rule]
  Cloud members -> pure members
  Sealed interface -> interfaceMembers interface
  ContextualValue contexts interface -> map (ContextualValue contexts) <$> interfaceMembers interface
  Solved assignments interface -> map (Solved assignments) <$> interfaceMembers interface
  Restricted conditions interface -> map (Restricted conditions) <$> interfaceMembers interface
  _ -> reject "namespace spread requires an interface relation"

resumeModule :: Monad m => ExportBoundary -> String -> [String] -> Environment -> Evaluation m Inspection
resumeModule boundary name keys captured = do
  named <- refreshNamed keys captured
  updated <- refreshSpread named
  if moduleUnfinished keys updated
    then pure (StoppedInspection (SavedLookup (ModuleExports boundary name keys updated) emptyEnvironment))
    else do
      let exportScope = withoutDirectContext updated
      members <- concatMapM (\key -> concatMapM
        (refineExport exportScope . Row (StringValue key) . resolve updated)
        (envFind [] (Source [key]) updated)) keys
      spreadMembers <- concatMapM (interfaceMembers . resolve updated)
        (envFind [] SpreadExports updated)
      spreads <- concatMapM (refineExport exportScope) spreadMembers
      pure (CompleteInspection [case boundary of
        ModuleBoundary -> Sealed (Cloud (List.nub (members ++ spreads)))
        NamespaceBoundary -> Cloud (List.nub (members ++ spreads))])

-- A namespace remains an ordinary interface value. Reconstruct its declaration
-- inside a private carrier module and select it; the carrier's sealing never
-- changes the returned namespace's import eligibility.
exportSource :: ExportBoundary -> String -> [Syntax.Declaration] -> Syntax.Expression
exportSource ModuleBoundary name declarations = Syntax.Module name declarations
exportSource NamespaceBoundary name declarations = Syntax.Apply
  (Syntax.Module "Inspection" [Syntax.Namespace name declarations]) (Syntax.Text name)

refreshSpread :: Monad m => Environment -> Evaluation m Environment
refreshSpread environment = case Map.lookup SpreadExports (pendingBindings environment) of
  Nothing -> pure environment
  Just work -> do
    result <- specializeWork environment work
    pure (case withoutCallWorlds result of
      CompleteInspection _ -> envInsert SpreadExports (reifiedKnownValues result) environment
      _ -> envPending SpreadExports (inspectionWork result) environment)

-- A module member can have explicit and spread contributions. The latter stay
-- ordinary relation applications, so rule keys and arbitrary inputs work too.
moduleMemberWork :: [String] -> Environment -> Value -> Work
moduleMemberWork keys captured argument = alternativeWork
  ([bindingWork captured (Source [key]) | StringValue key <- [bare argument], key `elem` keys]
    ++ [Application (bindingWork captured SpreadExports) (Evaluated argument)
       | envMember SpreadExports captured])

-- Only successful previews are transformed; incomplete membership remains in
-- its saved checkpoint. No proof witness replaces a result or pending work.
mapKnownInspection :: Monad m => (Value -> Evaluation m [Value]) -> Inspection -> Evaluation m Inspection
mapKnownInspection transform wrapped@(CallInspection _ _) =
  mapCallInspection (mapKnownInspection transform) wrapped
mapKnownInspection transform result = do
  values <- fmap List.nub (concatMapM transform (knownValues result))
  pure (carryInspectionProducer result (case result of
    CompleteInspection _ -> CompleteInspection values
    StoppedInspection saved -> StoppedInspection saved
    MixedInspection _ saved -> if null values then StoppedInspection saved else MixedInspection values saved))

reifiedKnownValues :: Inspection -> [Value]
reifiedKnownValues result = case result of
  CallInspection worlds target -> List.nub
    [scopeResult scope value | world <- worlds, scope <- contextsPure world,
      value <- reifiedKnownValues target]
  _ -> knownValues result

storeInspection :: Key -> Inspection -> Environment -> Environment
storeInspection key result environment = case withoutCallWorlds result of
  CompleteInspection _ -> envInsert key (reifiedKnownValues result) environment
  _ -> envPending key (inspectionWork result) environment

refineResult :: Monad m => Environment -> String -> Value -> Evaluation m [Value]
refineResult environment key value = map result <$> refineExport environment (Row (StringValue key) value)
  where
    result (Row _ output) = output
    result (ContextualValue contexts output) = ContextualValue contexts (result output)
    result (Solved assignments output) = Solved assignments (result output)
    result (Restricted conditions output) = Restricted conditions (result output)
    result output = output

refineInterface :: Monad m => Environment -> Value -> Evaluation m [Value]
refineInterface environment value = do
  members <- interfaceMembers value
  retained <- concatMapM (refineExport environment) members
  pure [Cloud (List.nub retained)]

-- Pending data must keep an established export world outside the whole
-- value, not merely as conditional fields. This is context retention, not an
-- existence proof or eager execution of the pending data. Nested module exports
-- already retain their own independent contribution boundaries.
retainDataExportContext :: Monad m => Environment -> Inspection -> Evaluation m (Maybe Inspection)
retainDataExportContext environment result
  | not (dataWork (inspectionWork result)) = pure (Just result)
  | otherwise = do
      let target = inspectionWork result
          package = Cloud (workValues target)
          identifiers = logicalIds package
          relevant = [(ids,contexts) | (ids,contexts) <- refinementEntries environment,
            any (`elem` identifiers) ids]
          supported = all (all (all proofContextSupported . contextsPure) . snd) relevant
      if null relevant then pure (Just result)
        else if not supported then pure Nothing else do
          worlds <- refineContexts emptyEnvironment relevant package
          scopes <- List.nub . concat <$> mapM (admit emptyEnvironment) worlds
          -- With no admissible world, retain the parent export checkpoint.
          -- Do not release raw partial data after losing its boundary records,
          -- or infer that independent contributions must also be absent.
          if null scopes then pure Nothing else do
            retained <- mapM (\scope -> do
              values <- concatMapM (attach scope) (knownValues result)
              let saved = SavedLookup (resolveWork scope target) scope
              pure (if null values then StoppedInspection saved else MixedInspection values saved)) scopes
            Just <$> combineInspection retained
  where
    dataWork (BindingOccurrence _ _ target) = dataWork target
    dataWork (Scoped _ target) = dataWork target
    dataWork ConstructCloud {} = True
    dataWork ConstructRow {} = True
    dataWork _ = False

refreshBindings :: Monad m => Environment -> Evaluation m Environment
refreshBindings environment = refreshNamed
  [name | (Source [name],_) <- Map.toList (pendingBindings environment)] environment

refreshNamed :: Monad m => [String] -> Environment -> Evaluation m Environment
refreshNamed keys initial = foldM refresh initial
  (List.sortOn (\name -> Map.findWithDefault maxBound (Source [name]) (bindingOrigins initial)) keys)
  where
    refresh environment name = case Map.lookup (Source [name]) (pendingBindings environment) of
      Nothing -> pure environment
      Just work -> do
        result <- specializeWork environment work
        case withoutCallWorlds result of
          CompleteInspection _ | Just target <- negativeRecheck result ->
            pure (envPending (Source [name]) (retainWorkOrigin work target) environment)
          CompleteInspection _ -> do
            -- A previously pending declaration can discover a successful
            -- guarded callee only now. Commit its exact producer requirements
            -- before storing the completed contribution; old call worlds are
            -- not evidence and remain outside this channel.
            required <- retainCompletedPositiveRequirements (occurrenceSupport work) result environment
            pure (envInsert (Source [name]) (reifiedKnownValues result) required)
          _ -> pure (envPending (Source [name]) (inspectionWork result) environment)

-- | Late completion transports only equations attached by the exact
-- producer to each returned contribution. Alternatives remain a disjunction;
-- an independent evidence-free alternative contributes the neutral world.
-- Original occurrence support remains attached even when output normalization
-- removes the callee from the returned data. Existing records with that same
-- direct support are conjoined, never replaced by a weaker alias world. All products are finite and use ordinary admission.
retainCompletedPositiveRequirements :: Monad m => [Int] -> Inspection -> Environment -> Evaluation m Environment
retainCompletedPositiveRequirements originalSupport result environment = do
  let alternatives = map producedFacts (knownValues result)
      factIdentifiers = concatMap (concatMap logicalIds . requirementValues) alternatives
      identifiers = List.sort (List.nub (originalSupport ++ factIdentifiers))
      key = Refinement identifiers
  if null factIdentifiers then pure environment else do
    worlds <- concatMapM requirementWorlds alternatives
    let previous = envFind [Cloud []] key environment
    joint <- withCallWorlds worlds (setCallWorlds previous (CompleteInspection []))
    pure (envInsert key (callWorlds joint) environment)

declarationKeys :: [Syntax.Declaration] -> [String]
declarationKeys = List.nub . concatMap keys
  where
    keys declaration = case declaration of
      Syntax.Bind name _ -> [name]
      Syntax.Namespace name _ -> [name]
      Syntax.Spread _ -> []
      Syntax.AnnotatedDeclaration _ target -> keys target

bindingWork :: Environment -> Key -> Work
bindingWork environment key = case Map.lookup key (pendingBindings environment) of
  Just work -> work
  Nothing -> alternativeWork (map Evaluated (envFind [] key environment))

bindingValues :: Environment -> Key -> [Value]
bindingValues environment = workValues . bindingWork environment

environmentValues :: Environment -> [Value]
environmentValues environment = concat (envElems environment)
  ++ concatMap workValues (Map.elems (pendingBindings environment))


withoutOccurrence :: Work -> Work
withoutOccurrence (BindingOccurrence _ _ work) = withoutOccurrence work
withoutOccurrence work = work

importInspection :: Monad m => Inspection -> Evaluation m Inspection
importInspection wrapped@(CallInspection _ _) = reifyInspection wrapped >>= importInspection
importInspection result = case result of
  CompleteInspection values -> CompleteInspection <$> mapM importClosed values
  StoppedInspection (SavedLookup work scope) -> do
    cloned <- freshenWork (Scoped scope (withoutOccurrence work))
    case cloned of
      Scoped freshScope (ModuleExports ModuleBoundary name keys captured) -> pure (StoppedInspection
        (SavedLookup (ModuleExports ModuleBoundary name keys (envUnion (contextEnvironment freshScope) captured)) emptyEnvironment))
      _ -> reject "import requires a sealed module definition"
  MixedInspection {} -> reject "import requires a sealed module definition"


-- | Import freshening is one finite renaming for the entire sealed context.
-- Assignment keys, directed dependency supports, saved work and closure captures
-- all use the same map. Nominal UUID identities are intentionally unchanged.
freshenWork :: Monad m => Work -> Evaluation m Work
freshenWork work = do
  state <- State.get
  let identifiers = List.sort (List.nub (allWorkIds work))
      first = nextLogical state
      renaming = Map.fromList (zip identifiers [first..])
  State.put state { nextLogical = first + length identifiers }
  pure (renameWork renaming work)

allEnvironmentIds :: Environment -> [Int]
allEnvironmentIds environment = concatMap keyIds (map fst (envToList environment))
  ++ concatMap allValueIds (concat (envElems environment))
  ++ concatMap allWorkIds (Map.elems (pendingBindings environment))
  ++ Map.elems (bindingOrigins environment) ++ Map.keys (completedBindings environment)
  ++ concatMap allValueIds (concat (Map.elems (completedBindings environment)))
  where
    keyIds (LogicalBinding identifier) = [identifier]
    keyIds (Refinement identifiers) = identifiers
    keyIds _ = []


allValueIds :: Value -> [Int]
allValueIds value = logicalIds value ++ case value of
  RuleGuard _ result -> allValueIds result
  ProducedEvidence facts result -> allValueIds result ++ concatMap allValueIds (requirementValues facts)
  OwnedGuard facts result -> allValueIds result ++ concatMap allValueIds (requirementValues facts)
  Rule _ _ captured -> allEnvironmentIds captured
  ContextualValue contexts result -> allValueIds result ++ concatMap allWorkIds contexts
  Solved bindings result -> allValueIds result ++ concatMap (allValueIds . snd) bindings
  Restricted conditions result -> allValueIds result ++ concat [allValueIds a ++ allValueIds b | (a,b) <- conditions]
  Row key result -> allValueIds key ++ allValueIds result
  Cloud members -> concatMap allValueIds members
  Operation _ values -> concatMap allValueIds values
  Sealed interface -> allValueIds interface
  _ -> []

allWorkIds :: Work -> [Int]
allWorkIds work = concatMap allValueIds (workValues work) ++ case work of
  BindingOccurrence origin support target -> origin : support ++ allWorkIds target
  Scoped scope nested -> allEnvironmentIds scope ++ allWorkIds nested
  Shared bindings _ scope -> allEnvironmentIds scope ++ concatMap (allWorkIds . snd) bindings
  Deferred _ scope -> allEnvironmentIds scope
  ModuleExports _ _ _ scope -> allEnvironmentIds scope
  StrictOperands operands target -> concat [allWorkIds proof ++ allWorkIds snapshot | (proof,snapshot) <- operands] ++ allWorkIds target
  Application f x -> allWorkIds f ++ allWorkIds x
  Alternatives xs -> concatMap allWorkIds xs
  ConstructCloud xs -> concatMap allWorkIds xs
  ConstructRow k v -> allWorkIds k ++ allWorkIds v
  Precipitation x -> allWorkIds x
  Guarded x c -> allWorkIds x ++ allWorkIds c
  Complement x -> allWorkIds x
  Evaluated _ -> []

renameEnvironment :: Map.Map Int Int -> Environment -> Environment
renameEnvironment renaming environment = Environment
  (Map.fromList [(key k,map (renameValue renaming) values) | (k,values) <- envToList environment])
  (Map.fromList [(key k,renameWork renaming work) | (k,work) <- Map.toList (pendingBindings environment)])
  (Map.fromList [(key k,identifier origin) | (k,origin) <- Map.toList (bindingOrigins environment)])
  (Map.fromList [(identifier origin,map (renameValue renaming) values) | (origin,values) <- Map.toList (completedBindings environment)])
  where
    identifier old = Map.findWithDefault old old renaming
    key (LogicalBinding old) = LogicalBinding (identifier old)
    key (Refinement olds) = Refinement (map identifier olds)
    key other = other

renameValue :: Map.Map Int Int -> Value -> Value
renameValue renaming value = case value of
  RuleGuard count result -> RuleGuard count (recur result)
  ProducedEvidence facts result -> ProducedEvidence (map (mapLeafRequirement recur) facts) (recur result)
  OwnedGuard facts result -> OwnedGuard (map (mapLeafRequirement recur) facts) (recur result)
  Logical old -> Logical (identifier old)
  ContextualValue contexts result -> ContextualValue (map (renameWork renaming) contexts) (recur result)
  Solved bindings result -> Solved [(identifier old,recur target) | (old,target) <- bindings] (recur result)
  Restricted conditions result -> Restricted [(recur a,recur b) | (a,b) <- conditions] (recur result)
  Row key result -> Row (recur key) (recur result)
  Cloud members -> Cloud (map recur members)
  Rule input output captured -> Rule input output (renameEnvironment renaming captured)
  Operation name values -> Operation name (map recur values)
  Sealed interface -> Sealed (recur interface)
  _ -> value
  where
    identifier old = Map.findWithDefault old old renaming
    recur = renameValue renaming

renameWork :: Map.Map Int Int -> Work -> Work
renameWork renaming work = case work of
  BindingOccurrence origin support target -> BindingOccurrence (Map.findWithDefault origin origin renaming) (map (\i -> Map.findWithDefault i i renaming) support) (recur target)
  Evaluated value -> Evaluated (renameValue renaming value)
  StrictOperands operands target -> StrictOperands [(recur proof,recur snapshot) | (proof,snapshot) <- operands] (recur target)
  Application f x -> Application (recur f) (recur x)
  Alternatives xs -> Alternatives (map recur xs)
  ConstructCloud xs -> ConstructCloud (map recur xs)
  ConstructRow k v -> ConstructRow (recur k) (recur v)
  Precipitation x -> Precipitation (recur x)
  Guarded x c -> Guarded (recur x) (recur c)
  Complement x -> Complement (recur x)
  Scoped scope x -> Scoped (renameEnvironment renaming scope) (recur x)
  Shared bindings body scope -> Shared [(i,recur x) | (i,x) <- bindings] body (renameEnvironment renaming scope)
  Deferred expression scope -> Deferred expression (renameEnvironment renaming scope)
  ModuleExports boundary name keys scope -> ModuleExports boundary name keys (renameEnvironment renaming scope)
  where recur = renameWork renaming

-- The paired guard path mirrors the existing allocation-sharing policy while
-- retaining each executed target. No Deferred target survives its execution.
inspectGuardOperand :: Monad m => Environment -> Core.Expression -> [Value]
  -> Evaluation m (Work,Inspection)
inspectGuardOperand environment target values = do
  branches <- concatMapM (\value -> do
    scopes <- admit environment value >>= mapM refreshBindings
    pure [(scope,conditionEvidence value) | scope <- scopes]) values
  allocating <- if length branches > 1 then mayAllocate environment target else pure False
  if allocating then do
    (work,shared) <- inspectOperand
      (envInsert Required [scopeResult scope (Cloud []) | (scope,_) <- branches] environment) target
    inspectOperandAlternatives
      [(inspectionWork shared,do
        result <- retainOwned facts shared >>= attachInspection scope
        pure (scopedWork scope work,result)) | (scope,facts) <- branches]
  else inspectOperandAlternatives
    [(Deferred target scope,withSourceFrame (Scoped scope) (Deferred target scope) $ do
      (work,result) <- inspectOperand scope target
      owned <- retainOwned facts result >>= attachInspection scope
      pure (scopedWork scope work,owned)) | (scope,facts) <- branches]


inspectGuardUsing :: Monad m
  => (Environment -> Core.Expression -> Evaluation m Inspection)
  -> ([LeafRequirement] -> Inspection -> Evaluation m Inspection)
  -> ([(Environment,[LeafRequirement])] -> Core.Expression -> Evaluation m Inspection -> Evaluation m Inspection)
  -> Environment -> Core.Expression -> [Value] -> Evaluation m Inspection
inspectGuardUsing inspectTarget own targetFrame environment target values = do
  branches <- concatMapM (\value -> do
    scopes <- admit environment value >>= mapM refreshBindings
    pure [(scope,conditionEvidence value) | scope <- scopes]) values
  allocating <- if length branches > 1 then mayAllocate environment target else pure False
  if allocating then do
    -- Construct once under all admitted worlds, then specialize immutable
    -- contributions; a condition disjunction must not replay target allocation.
    shared <- targetFrame branches target
      (inspectTarget (envInsert Required [scopeResult scope (Cloud []) | (scope,_) <- branches] environment) target)
    inspectSourceAlternatives
      [(inspectionWork shared, own facts shared >>= attachInspection scope) | (scope,facts) <- branches]
  else inspectSourceAlternatives
    [(Deferred target scope, withSourceFrame (Scoped scope) (Deferred target scope)
      (targetFrame [(scope,facts)] target (inspectTarget scope target)
        >>= own facts >>= attachInspection scope)) | (scope,facts) <- branches]


-- | Consume only the whole-association prefix after input matching. Its
-- successful conditions establish callee applicability even if the output then
-- stops. Ordinary output guards use 'inspectTail' and remain value-local.
-- Each descent removes one recorded guard. Conditions and target construction
-- keep their original outermost-first order and shared allocation action.
inspectRuleOutput :: Monad m => Int -> Environment -> Core.Expression -> Evaluation m Inspection
inspectRuleOutput 0 scope output = inspectTail scope output
inspectRuleOutput count scope expression = case expression of
  -- Construct the child callable before consuming its whole-association guards.
  -- Its own parameters do not exist until that callable is applied. This is
  -- also the construction boundary for guards independent of those parameters.
  Core.Guard target _ | count > 0,
    Just (input,_) <- guardedAssociation target, binds input -> inspectTail scope expression
  Core.Guard target condition | count > 0 -> do
    frozen <- suspendRuleOutput (count - 1) scope target
    case frozen of
      Deferred body captured -> do
        let residual = Rule (Core.Number 0) body captured
            callee = if count == 1 then residual else RuleGuard (count - 1) residual
            continue progress = Application (Guarded (Evaluated callee) progress)
              (Evaluated (IntegerValue 0))
            conditionWork = Deferred condition scope
        admitted <- withSourceFrame continue conditionWork
          (inspectTail scope condition >>= reifyInspection)
        previews <- inspectGuardUsing (inspectRuleOutput (count - 1)) activateCondition
          withApplicableOutputFrames captured body (knownValues admitted)
        case admitted of
          CompleteInspection _ -> pure previews
          _ -> combineInspection [previews,StoppedInspection
            (SavedLookup (continue (inspectionWork admitted)) emptyEnvironment)]
      _ -> rejectWith ImplementationError "pending whole-rule guard lost its frozen target"
  _ -> rejectWith ImplementationError "whole-rule output lost its recorded guard prefix"
  where
    activateCondition facts result = do
      worlds <- requirementWorlds facts
      withCallWorlds worlds result >>= retainProduced facts

-- Freeze counted guards as computation positions even when the underlying
-- output itself is another association. Only its actual future body retains
-- the usual association-construction boundary.
suspendRuleOutput :: Monad m => Int -> Environment -> Core.Expression -> Evaluation m Work
suspendRuleOutput 0 scope target = suspendAllocations scope target
suspendRuleOutput count scope expression = case expression of
  Core.Guard target condition | count > 0 -> do
    frozenCondition <- suspendAllocations scope condition
    case frozenCondition of
      Deferred conditionBody conditionScope -> do
        frozenTarget <- suspendRuleOutput (count - 1) conditionScope target
        case frozenTarget of
          Deferred targetBody targetScope -> pure (Deferred (Core.Guard targetBody conditionBody) targetScope)
          _ -> rejectWith ImplementationError "counted guard target lost its deferred scope"
      _ -> rejectWith ImplementationError "counted guard condition lost its deferred scope"
  _ -> rejectWith ImplementationError "counted guard allocation traversal lost its prefix"

-- | A budget checkpoint inside an output must retain independently established
-- applicability, not just an ambient solved scope. The private pending reference
-- stores the current Work hole in an ordinary constant-key rule; reconstruction
-- expands it through the existing generated-reference/source machinery. No
-- original input pattern or evaluated allocation is run again.
withApplicableOutputFrames :: Monad m => [(Environment,[LeafRequirement])]
  -> Core.Expression -> Evaluation m Inspection -> Evaluation m Inspection
withApplicableOutputFrames [] _ action = action
withApplicableOutputFrames branches@((scope,_):_) target action = do
  state <- State.get
  let origin = nextLogical state
      identifier = negate (origin + 1)
  State.put state { nextLogical = origin + 1 }
  let frame hole =
        let guardedHole = Guarded hole (Alternatives
              [Evaluated (scopeResult captured (Cloud [])) | (captured,_) <- branches])
            sharedHole = BindingOccurrence origin (occurrenceSupport guardedHole) guardedHole
        in alternativeWork
        [Application (Evaluated (ownedGuard facts (Rule (Core.Number 0)
          (Core.Local identifier) (envPending (Generated identifier) sharedHole captured))))
          (Evaluated (IntegerValue 0)) | (captured,facts) <- branches]
  withSourceFrame frame (Deferred target scope) action


-- Independent shared computations can be cached before an earlier one finishes.
-- This permits a later empty field to refute a complete-product guard without
-- pretending the earlier field has a successful value.
inspectSharing :: Monad m => Environment -> [(Int,Work)] -> Core.Expression -> Evaluation m Inspection
inspectSharing environment bindings body = case body of
  Core.Share identifier computation rest
    | not (usesGenerated (map fst bindings) computation) -> do
        result <- withSourceFrame
          (\hole -> Shared (bindings ++ [(identifier,hole)]) rest environment)
          (Deferred computation environment) (inspectTail environment computation)
        let next = case withoutCallWorlds result of
              CompleteInspection _ -> envInsert (Generated identifier) (reifiedKnownValues result) environment
              _ -> environment
        inspectSharing next (bindings ++ [(identifier,inspectionWork result)]) rest
          >>= withCallWorlds (callWorlds result)
  _ -> do
    let snapshot = Shared bindings body environment
    impossible <- withSourceFrame (const snapshot) snapshot (sharedConjunctionAbsent environment body)
    if definitelyAbsent environment body || impossible then pure (CompleteInspection [])
      else pure (StoppedInspection (SavedLookup (Shared bindings body environment) emptyEnvironment))

-- Completed fields of a desugared complete-product guard must admit a joint
-- world. A contradiction among any known fields refutes the conjunction even
-- when another field is unfinished. The proof never installs field witnesses
-- into the computation, nor assumes unfinished fields are absent.
sharedConjunctionAbsent :: Monad m => Environment -> Core.Expression -> Evaluation m Bool
sharedConjunctionAbsent environment expression = case expression of
  Core.Guard _ (Core.Not (Core.Select (Core.Choice negatives)))
    | Just identifiers <- mapM local negatives -> do
        let answers = [values | identifier <- identifiers,
              Just values <- [envLookup (Generated identifier) environment]]
        if not (proofContextSupported environment
            && all (all (all proofContextSupported . contextsPure)) answers)
          then pure False
          else null <$> foldM (\scopes values -> concatMapM
            (\scope -> concatMapM (admit scope) values) scopes) [environment] answers
  _ -> pure False
  where
    local (Core.Not (Core.Local identifier)) = Just identifier
    local _ = Nothing

usesGenerated :: [Int] -> Core.Expression -> Bool
usesGenerated identifiers expression = case expression of
  Core.Local identifier -> identifier `elem` identifiers
  Core.Apply f x -> usesGenerated identifiers f || usesGenerated identifiers x
  Core.Associate p r -> usesGenerated identifiers p || usesGenerated identifiers r
  Core.Collect h cs -> any (usesGenerated identifiers) (h:cs)
  Core.Choice members -> any (usesGenerated identifiers) members
  Core.Guard target condition -> usesGenerated identifiers target || usesGenerated identifiers condition
  Core.Not condition -> usesGenerated identifiers condition
  Core.Select operand -> usesGenerated identifiers operand
  Core.Share identifier computation body -> usesGenerated identifiers computation
    || usesGenerated (filter (/= identifier) identifiers) body
  _ -> False

-- Conservative definedness only: unknown is never absence. In particular the
-- complement of an empty cached result set is unconditional success, which can
-- refute a surrounding complement of a sum without inspecting other branches.
definitelyAbsent :: Environment -> Core.Expression -> Bool
definitelyAbsent environment expression = definition expression == Just False
  where
    definition node = case node of
      Core.Local identifier -> case envLookup (Generated identifier) environment of
        Just [] -> Just False
        Just values | any (not . contextual) values -> Just True
        _ -> Nothing
      Core.Not condition -> not <$> definition condition
      Core.Select (Core.Choice members) ->
        let states = map definition members
        in if Just True `elem` states then Just True
           else if all (== Just False) states then Just False else Nothing
      Core.Choice _ -> Just True
      Core.Guard target condition -> case (definition target,definition condition) of
        (Just False,_) -> Just False
        (_,Just False) -> Just False
        (Just True,Just True) -> Just True
        _ -> Nothing
      _ -> Nothing

inspectApply :: Monad m => Value -> Value -> Evaluation m Inspection
inspectApply function argument = do
  tickFor Profile.Lookup
  scopes <- admit emptyEnvironment function >>= concatMapM (`admit` argument)
  let application = Application (Evaluated function) (Evaluated argument)
  inspectSourceAlternatives
    [(scopedWork scope application, withSourceFrame (Scoped scope) application
      (do
        -- Keep operand constraints in the enclosing immutable scope. Embedding
        -- those wrappers again inside their own new use grows contexts on every
        -- refresh even though no information changed.
        safe <- admit emptyEnvironment (ContextualValue [Application
          (Evaluated (bare function)) (Evaluated (bare argument))] (Cloud []))
        result <- inspectBare scope (matchingEnvelope scope function) (envelopeBare argument)
          >>= attachInspection scope
        demanded <- if null (knownValues result) then pure result else
          withCallWorlds [matchingRequirement (case bare function of
            Logical identifier -> [identifier]; _ -> []) scope] result
        withCallWorlds [scopeResult world (Cloud []) | world <- safe] demanded)) | scope <- scopes]
  where
    inspectBare = inspectOwned []
    inspectOwned owners caller target actual = case target of
      ProducedEvidence facts body -> inspectOwned owners caller body actual >>= retainProduced facts
      OwnedGuard facts body -> inspectOwned (List.nub (owners ++ facts)) caller body actual
      ContextualValue {} -> inspectConditional owners caller target actual
      Solved {} -> inspectConditional owners caller target actual
      Restricted {} -> inspectConditional owners caller target actual
      Logical identifier -> do
        recordDiagnostic (Application (Evaluated target) (Evaluated actual)) ((stopDiagnostic UnresolvedApplication "callee is an unresolved logical variable")
          { diagnosticVariables = [identifier]
          , diagnosticObligations = ["refine the callee to a callable relation"] })
        pure (StoppedInspection (SavedLookup (Application (Evaluated (ownedGuard owners target)) (Evaluated actual)) emptyEnvironment))
      Sealed interface -> inspectOwned owners caller interface actual
      Cloud [] -> do
        recordProof AbsentLookup "the empty relation has no matching association"
        pure (CompleteInspection [])
      Cloud members -> do
        distinct <- literalUnique members
        inspectSourceAlternatives
          [(Application (Evaluated member) (Evaluated actual),
            if noncallableOperand member
              then pure (CompleteInspection [])
              else inspectOwned owners caller member actual) | member <- distinct]
      Row key output -> do
        attempts <- unifyMatch (MatchAttempt caller [Cloud []] [] True) key actual
        result <- inspectMatchedOutputs attempts $ \scope ->
          (Evaluated (scopeResult scope output),
            pure (CompleteInspection [scopeResult scope output]))
        activateMatchedOwner owners attempts result
      RuleGuard count body -> do
        (input,output,captured) <- checkedRuleGuard count body
        inspectRule count owners caller target input output captured actual
      Rule input output captured -> inspectRule 0 owners caller target input output captured actual
      _ -> CompleteInspection <$> applyBare target (resolve caller actual)
    inspectRule guardCount owners caller target input output captured actual = do
      let lexical = activateRule input captured
          localInverse = unsupportedLocalInverse lexical input
          preflightStop = unsupportedStructuralMatch input actual || localInverse
      attempted <- if preflightStop then do
        let message = if localInverse then "inverse matching through local declarations remains unresolved"
              else "matching symbolic association structure remains unresolved"
            reason = if localInverse then UnsupportedInverse else UnsupportedMatching
            diagnostic = (stopDiagnostic reason message)
              { diagnosticVariables = logicalIds actual
              , diagnosticObligations = ["match symbolic association structure"] }
        pure (Left (InspectionFailure UnsupportedEvaluation message [diagnostic] False))
        else attemptUnsupported (admitSaved lexical (contextEnvironment caller)
          >>= concatMapM (\scope -> matchAttempts (MatchAttempt scope [Cloud []] [] True) input actual))
      case attempted of
        Left failure -> do
          case failureDiagnostics failure of
            diagnostic:_ -> recordDiagnostic (Application (Evaluated target) (Evaluated actual)) (diagnostic
              { diagnosticVariables = logicalIds actual
              , diagnosticObligations = ["match the supplied value against the association input"] })
            [] -> pure ()
          allocatingPattern <- if preflightStop then pure False
            else matchingMayAllocate lexical input
          if allocatingPattern then raiseFailure failure
            else pure (StoppedInspection (SavedLookup
              (Application (Evaluated (ownedGuard owners target)) (Evaluated actual)) emptyEnvironment))
        Right attempts -> do
          let scopes = matchedScopes attempts
          if null scopes then recordProof ProvedMismatch "the association input does not match the supplied argument" else pure ()
          allocating <- if length scopes > 1 then mayAllocate lexical output else pure False
          result <- if allocating then do
            let readsParameters = referencesParameters (localNames input) output
            if readsParameters then rejectStop AllocationDependency "allocation under distinct parameter matches requires structural occurrence sharing"
              else do
                shared <- inspectRuleOutput guardCount (envInsert Required [scopeResult scope (Cloud []) | scope <- scopes] lexical) output
                inspectSourceAlternatives
                  [(inspectionWork shared, retainProduced facts shared >>= attachInspection scope)
                  | MatchAttempt scope _ facts True <- attempts]
          -- Match ordinary application: materialize completed outputs before
          -- another caller can compare them. Rendering at the outer probe
          -- boundary is too late, and would make inline and named uses differ.
          -- mapKnownInspection leaves pending work intact.
          else inspectMatchedOutputs attempts $ \scope ->
            (Deferred output scope, withSourceFrame (Scoped scope) (Deferred output scope)
              (inspectRuleOutput guardCount scope output
                >>= mapKnownInspection (\value -> (:[]) <$> materialize value)
                >>= attachInspection scope))
          withCallWorlds (matchedRequirements attempts) result
            >>= activateMatchedOwner owners attempts

    inspectConditional owners caller target actual = do
      scopes <- admit caller target
      inspectSourceAlternatives
        [(Application (Evaluated target) (Evaluated actual),
          inspectOwned owners scope (matchingEnvelope scope target) actual >>= attachInspection scope)
        | scope <- scopes]

    -- Applicability is established by finite matching, independently of output
    -- completion. A stopped output is still guarded by this successful callee
    -- match; a fixed mismatch and an unresolved callee do not activate it.
    activateMatchedOwner owners attempts result
      | null owners || null (matchedScopes attempts) = pure result
      | otherwise = do
          worlds <- requirementWorlds owners
          withCallWorlds worlds result >>= retainProduced owners

-- | Build the remaining application around a pending operand. Obtaining no
-- values at either position proves absence; a pending operand supplies no value
-- that could be passed to an ignoring function. Multiple alternative worlds need
-- a separate outcome-combination representation and remain an honest refusal.
inspectApplication :: Monad m => Inspection -> Inspection -> Evaluation m Inspection
inspectApplication wrapped@(CallInspection _ _) arguments =
  mapCallInspection (\functions -> inspectApplication functions arguments) wrapped
inspectApplication functions wrapped@(CallInspection _ _) =
  mapCallInspection (inspectApplication functions) wrapped
inspectApplication functions arguments = do
  let knownFunctions = knownValues functions
      knownArguments = knownValues arguments
      jointArguments = length knownArguments > 1 && any contextual knownArguments
      unfinished = case functions of CompleteInspection _ -> False; _ -> True
  checkConstructedCallAllocation knownFunctions knownArguments
  if unfinished && jointArguments then do
    -- Keep the argument worlds together until the callee is known. Splitting
    -- them now would hide a later allocating call behind singleton resumptions.
    -- The completed operands below are data, so previewing nonallocating known
    -- functions cannot replay operand effects or execute pending argument work.
    preview <- inspectApplicationOutcomes (CompleteInspection knownFunctions)
      (CompleteInspection knownArguments)
    let saved = SavedLookup (Application (inspectionWork functions)
          (inspectionWork arguments)) emptyEnvironment
    combineInspection [preview, StoppedInspection saved]
  else inspectApplicationOutcomes functions arguments

inspectApplicationOutcomes :: Monad m => Inspection -> Inspection -> Evaluation m Inspection
inspectApplicationOutcomes (CompleteInspection []) _ = pure (CompleteInspection [])
inspectApplicationOutcomes _ (CompleteInspection []) = pure (CompleteInspection [])
inspectApplicationOutcomes (CompleteInspection functions) (CompleteInspection arguments) = do
  uniqueFunctions <- literalUnique functions
  uniqueArguments <- literalUnique arguments
  inspectSourceAlternatives
    [(Application (Evaluated f) (Evaluated a),
      inspectApply f a >>= retainProduced (producedFacts f ++ producedFacts a))
    | f <- uniqueFunctions, a <- uniqueArguments]
inspectApplicationOutcomes (StoppedInspection saved) (CompleteInspection [argument]) =
  case saved of
    SavedLookup work scope | structuralRelation work -> demandRelation scope work argument
    _ -> continueApplication FunctionPosition saved argument
inspectApplicationOutcomes (CompleteInspection [function]) (StoppedInspection saved) =
  continueApplication ArgumentPosition saved function
inspectApplicationOutcomes functions arguments = do
  left <- inspectionBranches functions
  right <- inspectionBranches arguments
  if length left > 1 || length right > 1 then
    inspectSourceAlternatives
      [(Application (inspectionWork f) (inspectionWork a), inspectApplication f a)
      | f <- left, a <- right]
  else pure (StoppedInspection (SavedLookup
    (Application (inspectionWork functions) (inspectionWork arguments)) emptyEnvironment))

structuralRelation :: Work -> Bool
structuralRelation (BindingOccurrence _ _ work) = structuralRelation work
structuralRelation ModuleExports {} = True
structuralRelation (ConstructCloud _) = True
structuralRelation (ConstructRow _ _) = True
structuralRelation (Scoped _ work) = structuralRelation work
structuralRelation _ = False

-- Known keys can exclude an unfinished association without demanding its
-- output. This is relation lookup, not completion of the containing cloud.
demandRelation :: Monad m => Environment -> Work -> Value -> Evaluation m Inspection
demandRelation scope work argument = withSourceFrame (const lookupWork) lookupWork $ do
  tickFor Profile.Lookup
  case work of
    BindingOccurrence _ _ target -> demandRelation scope target argument
    ModuleExports boundary name keys captured -> do
      let environment = envUnion (contextEnvironment scope) captured
      (explicit,withExplicit) <- case argument of
        StringValue key | key `elem` keys -> do
          result <- inspectBinding environment (Source [key])
          normalized <- mapKnownInspection (refineResult environment key) result
          pure (normalized,storeInspection (Source [key]) result environment)
        StringValue _ -> pure (CompleteInspection [],environment)
        _ -> do
          (results,next) <- foldM (\(results,current) key -> do
            matches <- unify current (StringValue key) argument
            if null matches then pure (results,current) else do
              raw <- inspectBinding current (Source [key])
              members <- concatMapM (refineExport current . Row (StringValue key)) (knownValues raw)
              previews <- mapM (\member -> inspectApply
                (scopeResult current member) (scopeResult current argument)) members
              let pending = case withoutCallWorlds raw of
                    CompleteInspection _ -> []
                    _ -> [StoppedInspection (SavedLookup
                      (Application (ConstructRow (Evaluated (StringValue key))
                        (inspectionWork raw)) (Evaluated argument)) scope)]
              pure (results ++ previews ++ pending,storeInspection (Source [key]) raw current))
            ([],environment) keys
          result <- combineInspection results
          pure (result,next)
      (spread,updated) <- if envMember SpreadExports withExplicit then do
          interfaces <- inspectBinding withExplicit SpreadExports
          normalized <- mapKnownInspection (refineInterface withExplicit) interfaces
          result <- inspectApplication normalized (CompleteInspection [argument])
          pure (result,storeInspection SpreadExports interfaces withExplicit)
        else pure (CompleteInspection [],withExplicit)
      combined <- combineInspection [explicit,spread]
      scoped <- retainDataExportContext updated combined
      -- Retain the specialized raw member checkpoints, including already
      -- allocated leaves. Resumption re-enters this export boundary rather than
      -- bypassing its joint-context normalization or replaying original source.
      pure (case withoutCallWorlds combined of
        CompleteInspection _ -> combined
        _ | structuralRelation (inspectionWork combined), Just result <- scoped -> result
        _ -> let saved = SavedLookup (Application
                   (ModuleExports boundary name keys updated) (Evaluated argument)) scope
                 values = knownValues combined
             in if null values then StoppedInspection saved else MixedInspection values saved)
    ConstructCloud members -> literalUniqueWorks members
      >>= mapM (\member -> demandRelation scope member argument) >>= combineInspection
    ConstructRow key result -> do
      keys <- resumeWork scope key
      mapCallInspection (\outcome -> case outcome of
        CompleteInspection values -> do
          matches <- concatMapM (\value -> unify scope value argument) values
          mapM (\next -> resumeWork next result >>= attachInspection next) matches >>= combineInspection
        _ -> pure (StoppedInspection (SavedLookup (Application work (Evaluated argument)) scope))) keys
    Scoped saved target -> do
      scopes <- admitSaved scope saved
      mapM (\next -> demandRelation next target argument) scopes >>= combineInspection
    Evaluated value -> inspectApply (scopeResult scope value) (scopeResult scope argument)
    _ -> pure (StoppedInspection (SavedLookup (Application work (Evaluated argument)) scope))
  where
    -- Key probing is evidence for this lookup, not an independent result. Keep
    -- the specialized lookup intact while inspecting a key or an unused row.
    lookupWork = scopedWork scope (Application work (Evaluated argument))

inspectionWork :: Inspection -> Work
inspectionWork result = case result of
  CallInspection worlds target -> alternativeWork
    [scopedWork scope (inspectionWork target) | world <- worlds, scope <- contextsPure world]
  CompleteInspection [value] -> Evaluated value
  CompleteInspection values -> alternativeWork (map Evaluated values)
  StoppedInspection (SavedLookup work scope) -> scopedWork scope work
  MixedInspection _ (SavedLookup work scope) -> scopedWork scope work

scopedWork :: Environment -> Work -> Work
scopedWork scope work | Map.null (successfulBindings scope) && Map.null (pendingBindings scope) = resolveWork scope work
scopedWork scope work = Scoped scope work

alternativeWork :: [Work] -> Work
alternativeWork works = case concatMap alternativeMembers works of
  [work] -> work
  members -> Alternatives members

alternativeMembers :: Work -> [Work]
alternativeMembers (Alternatives members) = concatMap alternativeMembers members
alternativeMembers (Scoped scope target) = map (scopedWork scope) (alternativeMembers target)
alternativeMembers target = [target]

inspectionBranches :: Monad m => Inspection -> Evaluation m [Inspection]
inspectionBranches result = case result of
  CallInspection worlds target -> inspectionBranches target >>= mapM (withCallWorlds worlds)
  CompleteInspection values -> pure [CompleteInspection [value] | value <- values]
  StoppedInspection (SavedLookup work scope) -> split work >>= mapM (attachInspection scope)
  MixedInspection _ (SavedLookup work scope) -> split work >>= mapM (attachInspection scope)
  where
    split (Alternatives works) = concatMapM split works
    split (Scoped scope work) = split work >>= mapM (attachInspection scope)
    split (Evaluated value) = pure [CompleteInspection [value]]
    split work = pure [StoppedInspection (SavedLookup work emptyEnvironment)]

knownValues :: Inspection -> [Value]
knownValues (CallInspection _ result) = knownValues result
knownValues (CompleteInspection values) = values
knownValues (MixedInspection values _) = values
knownValues (StoppedInspection _) = []

inspectRow :: Monad m => Inspection -> Inspection -> Evaluation m Inspection
inspectRow wrapped@(CallInspection _ _) values = mapCallInspection (\keys -> inspectRow keys values) wrapped
inspectRow keys wrapped@(CallInspection _ _) = mapCallInspection (inspectRow keys) wrapped
inspectRow (CompleteInspection []) _ = pure (CompleteInspection [])
inspectRow _ (CompleteInspection []) = pure (CompleteInspection [])
inspectRow (CompleteInspection keys) (CompleteInspection values) = do
  rows <- concatMapM (\(key,value) -> do
    scopes <- admit emptyEnvironment key >>= concatMapM (`admit` value)
    pure [scopeResult scope (Row (envelopeBare key) (envelopeBare value))
      | scope <- scopes]) [(key,value) | key <- keys, value <- values]
  pure (CompleteInspection (List.nub rows))
inspectRow keys values = do
  completed <- inspectRow (CompleteInspection (knownValues keys)) (CompleteInspection (knownValues values))
  let saved = SavedLookup (ConstructRow (inspectionWork keys) (inspectionWork values)) emptyEnvironment
  pure (if null (knownValues completed) then StoppedInspection saved
    else MixedInspection (knownValues completed) saved)

constructCloud :: Monad m => [Work] -> Evaluation m Inspection
constructCloud works = do
  results <- collect [] works
  if all complete results then do
    value <- materialize (Cloud (List.nub (concatMap knownValues results)))
    pure (CompleteInspection [value])
  else pure (StoppedInspection (SavedLookup
    (ConstructCloud (concatMap (alternativeMembers . inspectionWork) results)) emptyEnvironment))
  where
    collect completed [] = pure completed
    collect completed (member:remaining) = do
      let frame hole = ConstructCloud (map inspectionWork completed ++ [hole] ++ remaining)
      result <- withSourceFrame frame member (resumeWork emptyEnvironment member)
      collect (completed ++ [result]) remaining
    complete (CallInspection _ target) = complete target
    complete (CompleteInspection _) = True
    complete _ = False

inspectPrecipitation :: Monad m => Inspection -> Evaluation m Inspection
inspectPrecipitation wrapped@(CallInspection _ _) = mapCallInspection inspectPrecipitation wrapped
inspectPrecipitation (CompleteInspection values) =
  CompleteInspection . List.nub <$> concatMapM (precipitate emptyEnvironment) values
inspectPrecipitation result = case inspectionWork result of
  ConstructCloud members -> inspectSourceAlternatives
    [(member, resumeWork emptyEnvironment member) | member <- members]
  Scoped scope (ConstructCloud members) -> inspectSourceAlternatives
    [(scopedWork scope member, resumeWork scope member) | member <- members]
  work -> do
    let snapshot = Precipitation work
    previews <- withSourceFrame (const snapshot) snapshot (cloudPreview emptyEnvironment work)
    let saved = SavedLookup (Precipitation work) emptyEnvironment
    pure (if null previews then StoppedInspection saved else MixedInspection previews saved)
  where
    cloudPreview scope work = case work of
      BindingOccurrence _ _ target -> cloudPreview scope target
      Scoped captured target -> admitSaved scope captured
        >>= concatMapM (\next -> cloudPreview next target)
      ConstructCloud members -> mapM (resumeWork scope) members
        >>= fmap (List.nub . concatMap knownValues) . mapM (attachInspection scope)
      _ -> pure []

-- | Strict availability is a finite role walk, not support-ID subtraction.
-- Guards and cloud members own conditional contributions; neither their payload
-- nor a callable capture establishes a caller prerequisite. An application does
-- require each complete operand snapshot, including an empty alternative set.
-- Nested applications retain their prerequisites before their computed outputs.
strictPrerequisites :: Work -> [Work]
strictPrerequisites = walk True
  where
    walk raw work = case work of
      StrictOperands operands _ -> List.nub (concat
        [walk False proof ++ directIdentity proof snapshot ++
          (if emptySnapshot snapshot then conditionalSupport proof
           else [snapshot | availabilityRestricted snapshot]) | (proof,snapshot) <- operands])
      BindingOccurrence _ _ target -> walk raw target
      Scoped scope target -> map (scopedWork scope) (walk raw target)
      ConstructRow key target -> walk raw key ++ walk raw target
      -- The target is conditional, but evaluating the condition itself can
      -- require an independent strict argument. A raw logical guard is only
      -- its contribution owner, never an independent requirement.
      Guarded _ condition -> walk False condition
      Precipitation target -> walk raw target
      Alternatives members -> case members of
        [] -> []
        [target] -> walk raw target
        _ -> let requirements = map (walk raw) members
             in if any null requirements then [] else
               [alternativeWork [StrictOperands [(Alternatives [],operand) | operand <- branch]
                  (Evaluated (Cloud [])) | branch <- requirements]]
      Evaluated logical@Logical {} | raw -> [Evaluated logical]
      _ -> []

-- A local zero-result computation is not an inconsistent caller world.
-- Only its conditional support can remain an independent prerequisite; e.g.
-- an explicitly empty precipitation has no such support. These finite walks
-- inspect cached producer structure and never run a discarded operand.
emptySnapshot :: Work -> Bool
emptySnapshot (Alternatives alternatives) = all emptySnapshot alternatives
emptySnapshot (Scoped _ target) = emptySnapshot target
emptySnapshot (BindingOccurrence _ _ target) = emptySnapshot target
emptySnapshot _ = False

conditionalSupport :: Work -> [Work]
conditionalSupport work = case work of
  BindingOccurrence _ _ target -> conditionalSupport target
  Scoped scope target -> map (scopedWork scope) (conditionalSupport target)
  Guarded target condition -> condition : conditionalSupport target
  Evaluated value | contextual value -> [Evaluated value]
  ConstructRow key output -> conditionalSupport key ++ conditionalSupport output
  Alternatives alternatives -> alternativesSupport alternatives
  Precipitation (ConstructCloud members) -> alternativesSupport members
  Precipitation target -> conditionalSupport target
  _ -> []
  where
    alternativesSupport alternatives = case map conditionalSupport alternatives of
      [] -> []
      branches | any null branches -> []
      branches -> [alternativeWork [StrictOperands [(Alternatives [],operand) | operand <- branch]
        (Evaluated (Cloud [])) | branch <- branches]]

-- A strict raw variable retains its public identity when observation has
-- specialized its snapshot to a literal. Conditional owners stop this walk.
directIdentity :: Work -> Work -> [Work]
directIdentity proof snapshot = case proof of
  BindingOccurrence _ _ target -> directIdentity target snapshot
  Scoped captured target -> map (scopedWork captured) (directIdentity target snapshot)
  Evaluated logical@(Logical identifier)
    | identifier `notElem` concatMap logicalIds (workValues snapshot) -> [Evaluated logical]
  _ -> []

-- Constructor availability is independent of member/capture contents. Retain
-- full conditional worlds, raw logical operands and empty/pending snapshots;
-- remove only values whose outer existence is unconditional.
availabilityRestricted :: Work -> Bool
availabilityRestricted work = case work of
  Evaluated value -> case value of
    RuleGuard _ target -> availabilityRestricted (Evaluated target)
    ProducedEvidence {} -> True
    OwnedGuard {} -> True
    ContextualValue {} -> True
    Solved {} -> True
    Restricted {} -> True
    Logical {} -> True
    _ -> False
  ConstructCloud _ -> False
  Alternatives members -> null members || all availabilityRestricted members
  BindingOccurrence _ _ target -> availabilityRestricted target
  Scoped scope target -> scopeResult scope (Cloud []) /= Cloud [] || availabilityRestricted target
  StrictOperands operands target -> not (null (strictPrerequisites (StrictOperands operands target)))
    || availabilityRestricted target
  _ -> True

strictSourcePrerequisites :: [(Work,Work)] -> Work -> [Work]
strictSourcePrerequisites operands target =
  [operand | operand <- strictPrerequisites (StrictOperands operands target),
    not (demanded operand target)]
  where
    same left right = semanticWork left == semanticWork right || case
        (availabilityValue left,availabilityValue right) of
      (Just a,Just b) -> semanticValue a == semanticValue b
      _ -> False
    -- A generated, unused argument alias is not an additional availability
    -- condition. Use the existing lexical projection, retaining every public
    -- identity and every identity visible in the remaining computation. Saved
    -- directed refinements remain opaque to this read-only comparison.
    visible = Set.fromList (concatMap logicalIds (payloads target))
    availabilityValue (BindingOccurrence _ _ inner) = availabilityValue inner
    availabilityValue (Scoped saved inner)
      | not (hasRefinements saved) = do
          value <- availabilityValue inner
          let public = concat [concatMap logicalIds values | (Source _,values) <- envToList saved]
              external = Set.unions [visible,Set.fromList public,Set.fromList (logicalIds value)]
          pure (projectInScope external (scopeResult saved value))
    availabilityValue (Evaluated value) = Just value
    availabilityValue _ = Nothing
    payloads (Scoped _ inner) = payloads inner
    payloads (BindingOccurrence _ _ inner) = payloads inner
    payloads (Application function argument) = payloads function ++ payloads argument
    payloads (Alternatives members) = concatMap payloads members
    payloads (ConstructCloud members) = concatMap payloads members
    payloads (ConstructRow key output) = payloads key ++ payloads output
    payloads (Guarded output condition) = payloads output ++ payloads condition
    payloads (Precipitation inner) = payloads inner
    payloads work = workValues work
    demanded operand (Alternatives members) = not (null members) && all (demanded operand) members
    demanded operand work = any (same operand) (children work)
      || any (demanded operand) (children work)
    children work = case work of
      Application function argument -> [function,argument]
      ConstructRow key output -> [key,output]
      BindingOccurrence _ _ inner -> children inner
      Scoped captured inner -> map (scopedWork captured) (children inner)
      Guarded _ condition -> children condition
      Precipitation inner -> children inner
      StrictOperands prior output -> strictSourcePrerequisites prior output ++ children output
      _ -> []

-- | Check immutable, already computed worlds without invoking saved work.
-- A stopped prerequisite remains stopped. Structural descent and finite folds
-- decrease the snapshot tree/list; admission uses the common bounded solver.
strictWorlds :: Monad m => Environment -> [Work] -> Evaluation m [Environment]
strictWorlds = strictWorldsWith True

-- Intrinsic fact admission never re-enters directed refinements. A surrounding
-- refinement traversal has already selected its record and will consume it;
-- restarting that traversal from a supporting availability fact would revisit
-- the same record. Both modes descend only finite snapshot children.
strictWorldsWith :: Monad m => Bool -> Environment -> [Work] -> Evaluation m [Environment]
strictWorldsWith refine scope = foldM
  (\worlds operand -> concatMapM (`availableWorlds` operand) worlds) [scope]
  where
    availableWorlds world operand = do
      tick
      case operand of
        Evaluated value -> (if refine then refineStored world value else pure [value])
          >>= concatMapM (admit world)
        Alternatives members -> concatMapM (availableWorlds world) members
        Scoped captured target -> admitSaved world captured
          >>= concatMapM (`availableWorlds` target)
        BindingOccurrence _ _ target -> availableWorlds world target
        StrictOperands operands target -> strictWorldsWith refine world
          (strictPrerequisites (StrictOperands operands target) ++ [target])
        ConstructCloud _ -> pure [world]
        ConstructRow key target -> availableWorlds world key
          >>= concatMapM (`availableWorlds` target)
        Guarded target condition -> availableWorlds world condition
          >>= concatMapM (`availableWorlds` target)
        _ -> rejectStop UnsupportedMatching "strict operand availability remains unresolved"

-- Ordinary ignored-argument applications preserve strict availability on
-- readback; no marker syntax or reflexive equality is used.
strictSource :: Monad m => [String] -> [Syntax.Expression] -> Syntax.Expression
  -> Evaluation m Syntax.Expression
strictSource occupied arguments body = do
  reserved <- reservedNames <$> State.get
  let names = sourceNames (Set.toList reserved ++ occupied) (length arguments)
  pure (foldr (\(name,argument) target ->
    Syntax.Apply (Syntax.Associate (Syntax.Introduce name) target) argument)
    body (zip names arguments))

-- Original operand dependencies survive a zero-output intermediate condition.
-- They select only caller requirements; they never certify positive equations
-- or change the meaning of a failed condition's required worlds.
inspectComplement :: Monad m => Work -> Environment -> Inspection -> Evaluation m Inspection
inspectComplement proof scope wrapped@(CallInspection _ target) =
  inspectComplement (withResultProducer proof wrapped) scope
    (target { inspectionProducer = Nothing })
inspectComplement proof scope result@(CompleteInspection values) = do
  attempted <- attemptUnsupported $ do
    bases <- strictWorlds (contextEnvironment scope)
      (strictPrerequisites (withResultProducer proof result))
    -- Conditional witnesses are cached contributions, not caller assumptions.
    -- Apply later directed refinements before testing their absence, after the
    -- independent strict floor has been checked. This never replays producers.
    concatMapM (\base -> do
      refined <- concatMapM (refineExistenceWitness base) values
      negateResults base refined) bases
  case attempted of
    Right scopes -> do
      let answers = [scopeResult branch (Cloud []) | branch <- scopes]
          outcome = if null answers then CompleteInspection [] else setCallWorlds answers (CompleteInspection answers)
          cached = scopedWork (contextEnvironment scope)
            (Complement (complementOperand (withResultProducer proof result) result))
      pure (setInspectionProducer (ProducerEvidence cached) outcome)
    Left failure -> do
      let work = Complement (complementOperand (withResultProducer proof result) result)
      mapM_ (recordDiagnostic work) (failureDiagnostics failure)
      pure (StoppedInspection (SavedLookup work scope))
inspectComplement proof scope result = do
  covered <- knownExistence scope result
  if covered then pure (CompleteInspection []) else
    pure (StoppedInspection (SavedLookup (Complement (complementOperand (withResultProducer proof result) result)) scope))

-- Only an explicit conditional owner can establish that its cached witness
-- has disappeared. Refining arbitrary equation payloads here would treat a
-- caller's alternative assignment as absence instead of complementing it.
refineExistenceWitness :: Monad m => Environment -> Value -> Evaluation m [Value]
refineExistenceWitness scope value
  | any existence (conditionEvidence value) = refineStored scope value
  | otherwise = pure [value]
  where
    existence Existence {} = True
    existence _ = False

withResultProducer :: Work -> Inspection -> Work
withResultProducer proof result = case inspectionProducer result of
  Nothing -> proof
  Just (ProducerEvidence body) -> StrictOperands
    [(proof,Evaluated (Cloud [])),(body,Evaluated (Cloud []))] (inspectionWork result)

-- Producer syntax is never replayed. Only strict snapshots and the computed
-- result cross the reusable source/execution boundary.
complementOperand :: Work -> Inspection -> Work
complementOperand proof result = case strictPrerequisites proof of
  [] -> inspectionWork result
  requirements -> StrictOperands [(Alternatives [],operand) | operand <- requirements]
    (inspectionWork result)

-- Known conditional witnesses yield progress in their own worlds. Keep the
-- whole guarded checkpoint as well: uncovered worlds may still produce answers.
-- Frozen allocation occurrences are shared between previews and that checkpoint.
inspectPendingGuard :: Monad m => Environment -> Work -> Inspection -> Evaluation m Inspection
inspectPendingGuard scope target wrapped@(CallInspection _ _) =
  mapCallInspection (inspectPendingGuard scope target) wrapped
inspectPendingGuard scope target admitted = do
  let snapshot = scopedWork scope (Guarded target (inspectionWork admitted))
  covered <- withSourceFrame (const snapshot) snapshot (knownExistence scope admitted)
  if covered then resumeWork scope target else withSourceFrame (const snapshot) snapshot $ do
    branches <- concatMapM (\value -> do
      scopes <- admit scope value
      pure [(next,conditionEvidence value) | next <- scopes]) (knownValues admitted)
    previews <- mapM (\(next,facts) -> resumeWork next target
      >>= retainOwned facts >>= attachInspection next) branches
    let values = List.nub (concatMap knownValues previews)
        saved = SavedLookup (Guarded target (inspectionWork admitted)) scope
    pure (if null values then StoppedInspection saved else MixedInspection values saved)

-- | Detect an admitted but unsupported structural obligation before walking
-- earlier siblings that could allocate. This is deliberately a possibility
-- check over finite shapes: a positive result suspends the whole original
-- lookup, and never claims either success or absence. No expression is run.
unsupportedStructuralMatch :: Core.Expression -> Value -> Bool
unsupportedStructuralMatch patternExpression value = case (patternExpression,bare value) of
  (Core.Associate _ _,RuleGuard {}) -> True
  (Core.Associate _ _,Rule {}) -> True
  (Core.Associate key output,Row actualKey actualOutput) ->
    unsupportedStructuralMatch key actualKey || unsupportedStructuralMatch output actualOutput
  (Core.Choice patterns,Cloud members) -> or
    [unsupportedStructuralMatch patternMember member | patternMember <- patterns,member <- members]
  (Core.Guard target _,_) -> unsupportedStructuralMatch target value
  (Core.Share _ _ body,_) -> unsupportedStructuralMatch body value
  _ -> False

-- | Refuse a known local-declaration inverse before any sibling matching can
-- allocate. Only closed existing references are inspected; missing or computed
-- targets retain the general matcher boundary. The original lookup is saved.
unsupportedLocalInverse :: Environment -> Core.Expression -> Bool
unsupportedLocalInverse environment expression = case expression of
  Core.Apply function argument -> localFunction function || children function argument
  Core.Associate input output -> children input output
  Core.Choice members -> any (unsupportedLocalInverse environment) members
  Core.Guard target condition -> children target condition
  Core.Share _ computation body -> children computation body
  Core.Not target -> unsupportedLocalInverse environment target
  Core.Select target -> unsupportedLocalInverse environment target
  _ -> False
  where
    children left right = unsupportedLocalInverse environment left || unsupportedLocalInverse environment right
    localFunction target = case guardedAssociation target of
      Just (input,output) | binds input -> containsLocalDeclarations output
      _ -> case target of
        Core.Choice members -> any localFunction members
        _ -> maybe False localOutput (knownRelation environment target)
    localOutput value = case value of
      Rule _ output _ -> containsLocalDeclarations output
      Cloud members -> any localOutput members
      Sealed interface -> localOutput interface
      RuleGuard _ target -> localOutput target
      ProducedEvidence _ target -> localOutput target
      OwnedGuard _ target -> localOutput target
      ContextualValue _ target -> localOutput target
      Solved _ target -> localOutput target
      Restricted _ target -> localOutput target
      _ -> False

-- | Matching traverses association inputs and outputs, unlike construction of
-- a callable. Pending bindings are conservatively allocation-capable. Inspect
-- only immutable semantic captures, never completion caches. Every recursive
-- step descends finite syntax/value/capture data and consumes reduction fuel.
matchingMayAllocate :: Monad m => Environment -> Core.Expression -> Evaluation m Bool
matchingMayAllocate environment expression = do
  tickFor Profile.Matching
  let children nodes = or <$> mapM (matchingMayAllocate environment) nodes
      value candidate = case candidate of
        Rule input output captured -> (||) <$> matchingMayAllocate captured input
          <*> matchingMayAllocate captured output
        Cloud members -> or <$> mapM value members
        Row key output -> (||) <$> value key <*> value output
        RuleGuard _ body -> value body
        ProducedEvidence _ _ -> pure True
        OwnedGuard _ _ -> pure True
        ContextualValue _ _ -> pure True
        Solved assignments output -> (||) <$> (or <$> mapM (value . snd) assignments) <*> value output
        Restricted exclusions output -> (||) <$> (or <$> mapM (\(a,b) -> (||) <$> value a <*> value b) exclusions) <*> value output
        Sealed output -> value output
        Operation _ arguments -> or <$> mapM value arguments
        _ -> pure False
      binding key = case Map.lookup key (pendingBindings environment) of
        Just _ -> pure True
        Nothing -> or <$> mapM value (envFind [] key environment)
  case expression of
    Core.New -> pure True
    Core.Free -> pure True
    Core.Name name -> if length name > 1 then pure True else binding (Source name)
    Core.Local identifier -> binding (Generated identifier)
    Core.Associate input output -> children [input,output]
    Core.Apply function argument -> do
      constructing <- children [function,argument]
      calling <- callMayAllocate environment function
      pure (constructing || calling)
    Core.Guard target condition -> children [target,condition]
    Core.Collect h cs -> children (h:cs)
    Core.Choice members -> children members
    Core.Share _ computation body -> children [computation,body]
    Core.Not condition -> children [condition]
    Core.Select operand -> children [operand]
    Core.Let {} -> pure True
    Core.Module {} -> pure True
    Core.Import {} -> pure True
    Core.Unsupported {} -> pure True
    _ -> pure False

raiseFailure :: Monad m => InspectionFailure -> Evaluation m a
raiseFailure failure = do
  state <- State.get
  Trans.lift (Trans.lift (Except.throwE (EvaluationFault failure state)))

-- | A finite collection of known answers may establish existence even while
-- other alternatives remain unfinished. Complement their joint contexts in the
-- current immutable world: only an empty complement proves complete coverage.
-- A conditional witness alone never establishes unconditional success. This is
-- a definedness proof, not materialization of the unfinished alternative set.
-- The finite complement traversal and its unifications consume the usual budget.
knownExistence :: Monad m => Environment -> Inspection -> Evaluation m Bool
knownExistence scope result = do
  covered <- proofCoverage scope (knownValues result)
  if covered then pure True else case result of
    CallInspection _ target -> knownExistence scope target
    CompleteInspection _ -> pure False
    StoppedInspection (SavedLookup work saved) -> savedExistence scope (Scoped saved work)
    MixedInspection _ (SavedLookup work saved) -> savedExistence scope (Scoped saved work)

-- Proof search is optional: unsupported higher-order comparison must retain
-- the original residual rather than promote a failed proof attempt to an error.
-- This gate covers joint contexts only; the returned witness payload is irrelevant.
proofCoverage :: Monad m => Environment -> [Value] -> Evaluation m Bool
proofCoverage _ answers | any (not . contextual) answers = pure True
proofCoverage scope answers
  | proofContextSupported scope
      && all (all proofContextSupported . contextsPure) answers = do
      attempted <- attemptUnsupported (negateResults scope answers)
      pure (case attempted of Right branches -> null branches; Left _ -> False)
  | otherwise = pure False

proofContextSupported :: Environment -> Bool
proofContextSupported = all firstOrder . environmentValues . contextEnvironment
  where
    firstOrder value = case value of
      Logical _ -> True
      IntegerValue _ -> True
      StringValue _ -> True
      Symbol _ -> True
      Row a b -> firstOrder a && firstOrder b
      Cloud members -> all firstOrder members
      Solved bindings result -> all (firstOrder . snd) bindings && firstOrder result
      Restricted conditions result -> all (\(a,b) -> firstOrder a && firstOrder b) conditions
        && firstOrder result
      Sealed result -> firstOrder result
      _ -> False

-- Read-only proof over finite saved construction. In particular Shared fields
-- supply existence facts, never replacement values: using a single witness as
-- a generated binding would silently discard the unfinished field membership.
savedExistence :: Monad m => Environment -> Work -> Evaluation m Bool
savedExistence scope work = do
  tick
  case work of
    Evaluated value -> proofCoverage scope [value]
    BindingOccurrence _ _ target -> savedExistence scope target
    Alternatives members -> or <$> mapM (savedExistence scope) members
    ConstructCloud _ -> pure True
    Scoped saved target
      | not (proofContextSupported scope && proofContextSupported saved) -> pure False
      | otherwise -> do
          scopes <- admitSaved scope saved
          covered <- proofCoverage scope [scopeResult next (Cloud []) | next <- scopes]
          if not covered then pure False
            else and <$> mapM (`savedExistence` target) scopes
    Shared bindings body captured
      | not (proofContextSupported scope && proofContextSupported captured) -> pure False
      | otherwise -> do
          let environment = resolveEnvironment scope captured
          facts <- mapM (\(identifier,target) -> do
            exists <- savedExistence scope target
            pure (identifier,exists)) bindings
          pure (definition environment facts body == Just True)
    _ -> pure False
  where
    definition environment facts node = case node of
      Core.Local identifier -> case lookup identifier facts of
        Just True -> Just True
        _ -> case envLookup (Generated identifier) environment of
          Just [] -> Just False
          Just values | any (not . contextual) values -> Just True
          _ -> Nothing
      Core.Not condition -> not <$> definition environment facts condition
      Core.Select (Core.Choice members) ->
        let states = map (definition environment facts) members
        in if Just True `elem` states then Just True
           else if all (== Just False) states then Just False else Nothing
      Core.Choice _ -> Just True
      Core.Guard target condition -> case
          (definition environment facts target,definition environment facts condition) of
        (Just False,_) -> Just False
        (_,Just False) -> Just False
        (Just True,Just True) -> Just True
        _ -> Nothing
      _ -> Nothing

data Position where
  FunctionPosition :: Position
  ArgumentPosition :: Position

continueApplication :: Monad m => Position -> SavedLookup -> Value -> Evaluation m Inspection
continueApplication position (SavedLookup work saved) value = do
  scopes <- admit saved value
  mapM (\scope -> do
    refreshed <- refreshWork scope work
    let actual = resolve scope (bare value)
        assemble pending operand = case position of
          FunctionPosition -> Application pending (Evaluated operand)
          ArgumentPosition -> Application (Evaluated operand) pending
    mapCallInspection (\outcome -> case outcome of
      StoppedInspection (SavedLookup pending next) -> pure (StoppedInspection
        (SavedLookup (assemble pending (resolve next actual)) next))
      result -> case position of
        FunctionPosition -> inspectApplication result (CompleteInspection [scopeResult scope actual])
        ArgumentPosition -> inspectApplication (CompleteInspection [scopeResult scope actual]) result) refreshed) scopes
    >>= combineInspection

-- A later operand can refine a previously unknown callee. Resume only if the
-- immutable substitution actually changes saved leaves; unchanged checkpoints
-- must not trigger a resume/build loop. Evaluated leaves are never re-executed.
-- Traversal consumes a finite Work tree; any newly enabled beta reduction uses
-- the existing common reduction budget and occurs-checked finite substitutions.
refreshWork :: Monad m => Environment -> Work -> Evaluation m Inspection
refreshWork scope work =
  let resolved = resolveWork scope work
  in if resolved == work then pure (StoppedInspection (SavedLookup resolved scope))
    else resumeWork scope resolved

resumeWork :: Monad m => Environment -> Work -> Evaluation m Inspection
resumeWork scope work = withSourceLeaf (scopedWork scope work) $ do
  tick
  case work of
    BindingOccurrence origin support target -> case Map.lookup origin (completedBindings scope) of
      Just values -> CompleteInspection <$> concatMapM (attach scope) values
      Nothing -> memoOccurrence scope origin support target (resumeWork scope target >>= retainOccurrence origin support)
    Evaluated value -> CompleteInspection <$> attach scope value
    StrictOperands operands target -> do
      attempted <- attemptUnsupported (strictWorlds scope (strictPrerequisites (StrictOperands operands target)))
      case attempted of
        Right worlds -> inspectSourceAlternatives
          [(scopedWork world target,do
            result <- resumeWork world target
            let proof = StrictOperands
                  ([(scopedWork world original,scopedWork world snapshot)
                    | (original,snapshot) <- operands]
                    ++ [(producerWork result,Evaluated (Cloud []))])
                  (inspectionWork result)
            pure (setInspectionProducer (ProducerEvidence proof) result))
          | world <- worlds]
        Left _ -> pure (StoppedInspection (SavedLookup work scope))
    Application function argument -> do
      functions <- withSourceFrame (\hole -> Application hole (scopedWork scope argument))
        (scopedWork scope function) (resumeWork scope function)
      arguments <- withSourceFrame (Application (inspectionWork functions))
        (scopedWork scope argument) (resumeWork scope argument)
      result <- withSourceLeaf (Application (inspectionWork functions) (inspectionWork arguments))
        (inspectApplication functions arguments)
      pure (setInspectionProducer
        (ProducerEvidence (applicationProducer function functions argument arguments result)) result)
    Alternatives alternatives -> inspectSourceAlternatives
      [(scopedWork scope alternative, resumeWork scope alternative) | alternative <- alternatives]
    ConstructCloud members -> constructCloud (map (scopedWork scope) members)
    ConstructRow key result -> do
      keys <- withSourceFrame (\hole -> ConstructRow hole (scopedWork scope result))
        (scopedWork scope key) (resumeWork scope key)
      values <- withSourceFrame (ConstructRow (inspectionWork keys))
        (scopedWork scope result) (resumeWork scope result)
      withSourceLeaf (ConstructRow (inspectionWork keys) (inspectionWork values)) (inspectRow keys values)
    Precipitation operand -> do
      result <- withSourceFrame Precipitation (scopedWork scope operand) (resumeWork scope operand)
      withSourceLeaf (Precipitation (inspectionWork result)) (inspectPrecipitation result)
    Complement condition -> inspectNegationWork scope condition
    Guarded target condition -> do
      admitted <- withSourceFrame (Guarded (scopedWork scope target))
        (scopedWork scope condition)
        (resumeWork scope condition >>= mapKnownInspection (refineStored scope))
      withSourceLeaf (Guarded (scopedWork scope target) (inspectionWork admitted)) $
        mapCallInspection (\outcome -> case outcome of
          CompleteInspection values -> do
            branches <- concatMapM (\value -> do
              scopes <- admit scope value
              pure [(next,conditionEvidence value) | next <- scopes]) values
            inspectSourceAlternatives
              [(scopedWork next target, resumeWork next target
                >>= retainOwned facts
                >>= attachInspection next) | (next,facts) <- branches]
          _ -> inspectPendingGuard scope target outcome) admitted
    Scoped saved target -> do
      scopes <- admitSaved scope saved
      inspectSourceAlternatives [(scopedWork next target, resumeWork next target) | next <- scopes]
    Shared bindings body captured -> do
      results <- collectBindings [] bindings
      let environment = foldl (\current (identifier,result) -> case withoutCallWorlds result of
            CompleteInspection _ -> envInsert (Generated identifier) (reifiedKnownValues result) current
            _ -> current) (resolveEnvironment scope captured) results
      result <- if all (\(_,outcome) -> case withoutCallWorlds outcome of CompleteInspection _ -> True; _ -> False) results then
        inspectTail environment body
        else inspectSharing environment [(identifier,inspectionWork outcome) | (identifier,outcome) <- results] body
      foldM (\outcome (_,prior) -> withCallWorlds (callWorlds prior) outcome) result results
      where
        collectBindings completed [] = pure completed
        collectBindings completed ((identifier,computation):remaining) = do
          let frame hole = scopedWork scope (Shared
                ([(i,inspectionWork result) | (i,result) <- completed] ++ [(identifier,hole)] ++ remaining) body captured)
          result <- withSourceFrame frame (scopedWork scope computation) (resumeWork scope computation)
          collectBindings (completed ++ [(identifier,result)]) remaining
    ModuleExports boundary name keys captured -> resumeModule boundary name keys (envUnion (contextEnvironment scope) captured)
    Deferred expression captured -> inspectTail (resolveEnvironment scope captured) expression


-- Original supports survive specialization; a later contribution to the same
-- public key includes the dependencies of earlier pending occurrences.
occurrenceSupport :: Work -> [Int]
occurrenceSupport work = case work of
  BindingOccurrence _ support _ -> support
  Alternatives alternatives -> concatMap occurrenceSupport alternatives
  Scoped _ target -> occurrenceSupport target
  _ -> concatMap logicalIds (workValues work)

retainOccurrence :: Monad m => Int -> [Int] -> Inspection -> Evaluation m Inspection
retainOccurrence origin support wrapped@(CallInspection _ _) =
  mapCallInspection (retainOccurrence origin support) wrapped
retainOccurrence origin support result = pure (carryInspectionProducer result (case result of
  CompleteInspection _ -> result
  StoppedInspection _ -> StoppedInspection (SavedLookup (BindingOccurrence origin support (inspectionWork result)) emptyEnvironment)
  MixedInspection values _ -> MixedInspection values (SavedLookup (BindingOccurrence origin support (inspectionWork result)) emptyEnvironment)))

resolveWork :: Environment -> Work -> Work
resolveWork scope work = case work of
  BindingOccurrence origin support target -> case Map.lookup origin (completedBindings scope) of
    Just values -> alternativeWork (map (Evaluated . resolve scope) values)
    Nothing -> BindingOccurrence origin support (resolveWork scope target)
  Evaluated value -> Evaluated (resolve scope value)
  StrictOperands operands target -> StrictOperands [(resolveWork scope proof,resolveWork scope snapshot) | (proof,snapshot) <- operands] (resolveWork scope target)
  Application function argument -> Application (resolveWork scope function) (resolveWork scope argument)
  Alternatives alternatives -> Alternatives (map (resolveWork scope) alternatives)
  ConstructCloud members -> ConstructCloud (map (resolveWork scope) members)
  ConstructRow key result -> ConstructRow (resolveWork scope key) (resolveWork scope result)
  Precipitation operand -> Precipitation (resolveWork scope operand)
  Complement operand -> Complement (resolveWork scope operand)
  Guarded target condition -> Guarded (resolveWork scope target) (resolveWork scope condition)
  Scoped saved target -> Scoped (resolveEnvironment scope saved) (resolveWork scope target)
  Shared bindings body captured -> Shared [(identifier,resolveWork scope computation)
    | (identifier,computation) <- bindings] body (resolveEnvironment scope captured)
  ModuleExports boundary name keys captured -> ModuleExports boundary name keys (resolveEnvironment scope captured)
  Deferred expression captured -> Deferred expression (resolveEnvironment scope captured)

workValues :: Work -> [Value]
workValues work = case work of
  BindingOccurrence _ _ target -> workValues target
  Evaluated value -> [value]
  StrictOperands operands target -> concatMap workValues (strictSourcePrerequisites operands target ++ [target])
  Application function argument -> workValues function ++ workValues argument
  Alternatives alternatives -> concatMap workValues alternatives
  ConstructCloud members -> concatMap workValues members
  ConstructRow key result -> workValues key ++ workValues result
  Precipitation operand -> workValues operand
  Complement operand -> workValues operand
  Guarded target condition -> workValues target ++ workValues condition
  Scoped scope target -> scopeResult scope (Cloud []) : workValues target
  Shared bindings body captured -> concatMap (workValues . snd) bindings ++
    environmentValues (foldr (envDelete . Generated . fst)
      (usedCapture (Core.Choice []) body captured) bindings)
  ModuleExports _ _ keys captured -> concatMap (bindingValues captured . Source . pure) keys
    ++ bindingValues captured SpreadExports
  Deferred expression captured -> environmentValues (usedCapture (Core.Choice []) expression captured)

attachInspection :: Monad m => Environment -> Inspection -> Evaluation m Inspection
attachInspection scope result = do
  outcome <- attachInspectionBare scope result
  pure (case inspectionProducer result of
    Nothing -> outcome
    Just (ProducerEvidence proof) -> case inspectionProducer outcome of
      Just (ProducerEvidence progressed) ->
        -- Preserve only the old availability floor, not the old producer tree.
        -- Newly resumed bodies supply their own roles; unchanged attachments
        -- below retain their exact existing record without another wrapper.
        let prerequisites = strictPrerequisites (scopedWork scope proof)
            combined = StrictOperands
              ([(Alternatives [],operand) | operand <- prerequisites]
                ++ [(progressed,Evaluated (Cloud []))]) (inspectionWork outcome)
        in setInspectionProducer (ProducerEvidence combined) outcome
      Nothing -> setInspectionProducer (ProducerEvidence (scopedWork scope proof)) outcome)

attachInspectionBare :: Monad m => Environment -> Inspection -> Evaluation m Inspection
attachInspectionBare scope result = case result of
  CallInspection worlds target -> do
    specialized <- filterM (fmap (not . null) . admit scope) worlds
    attachInspection scope target >>= withCallWorlds specialized
  CompleteInspection values -> CompleteInspection <$> concatMapM (attach scope) values
  StoppedInspection (SavedLookup work saved) -> do
    scopes <- admitSaved scope saved
    mapM (\next -> refreshWork next work) scopes >>= combineInspection
  MixedInspection _ (SavedLookup work saved) -> do
    scopes <- admitSaved scope saved
    mapM (\next -> resumeWork next work) scopes >>= combineInspection

combineInspection :: Monad m => [Inspection] -> Evaluation m Inspection
combineInspection inputs = do
  result <- combineOutcomes (map withoutCallWorlds inputs)
  let contributing = filter (\input -> case withoutCallWorlds input of
        CompleteInspection [] -> False
        _ -> True) inputs
      required = if null contributing then inputs else contributing
  let outcome = setCallWorlds (if null required then [Cloud []] else concatMap callWorlds required) result
      evidence = alternativeWork [producerWork input | input <- inputs]
      hasProducer input = case inspectionProducer input of Just _ -> True; Nothing -> False
  pure (if any hasProducer inputs
    then setInspectionProducer (ProducerEvidence evidence) outcome
    else outcome)
  where
  combineOutcomes results = do
    values <- literalUnique (concatMap knownValues results)
    case [saved | StoppedInspection saved <- results] of
      [] | all complete results -> pure (CompleteInspection values)
      [saved] | null values, length results == 1 -> pure (StoppedInspection saved)
      _ -> do
        works <- literalUniqueWorks (concatMap (alternativeMembers . inspectionWork) results)
        let saved = SavedLookup (alternativeWork works) emptyEnvironment
        pure (if null values then StoppedInspection saved else MixedInspection values saved)
    where
      complete (CompleteInspection _) = True
      complete _ = False

-- Module binders are public keys, so hygiene must rename enclosing generated
-- binders rather than alter those declarations. This finite traversal reserves
-- every future local declaration before allocating reconstruction names.
workBinderNames :: Work -> [String]
workBinderNames work = case work of
  BindingOccurrence _ _ target -> workBinderNames target
  Evaluated value -> valueNames value
  StrictOperands operands target -> concat [workBinderNames proof ++ workBinderNames snapshot | (proof,snapshot) <- operands] ++ workBinderNames target
  Application f x -> workBinderNames f ++ workBinderNames x
  Alternatives xs -> concatMap workBinderNames xs
  ConstructCloud xs -> concatMap workBinderNames xs
  ConstructRow k v -> workBinderNames k ++ workBinderNames v
  Precipitation x -> workBinderNames x
  Guarded x c -> workBinderNames x ++ workBinderNames c
  Complement x -> workBinderNames x
  Scoped _ x -> workBinderNames x
  Shared bindings body _ -> concatMap (workBinderNames . snd) bindings ++ expressionNames body
  ModuleExports _ _ keys _ -> keys
  Deferred expression _ -> expressionNames expression
  where
    valueNames value = case value of
      RuleGuard _ result -> valueNames result
      ProducedEvidence facts result -> valueNames result ++ concatMap valueNames (requirementValues facts)
      OwnedGuard facts result -> valueNames result ++ concatMap valueNames (requirementValues facts)
      Rule input output captured -> expressionNames input ++ expressionNames output
        ++ concatMap valueNames (environmentValues (usedCapture input output captured))
      ContextualValue contexts result -> valueNames result ++ concatMap workBinderNames contexts
      Solved _ result -> valueNames result
      Restricted _ result -> valueNames result
      Row key result -> valueNames key ++ valueNames result
      Cloud members -> concatMap valueNames members
      Sealed interface -> valueNames interface
      Operation _ values -> concatMap valueNames values
      _ -> []
    expressionNames expression = case expression of
      Core.Let declarations body -> concatMap declarationNames declarations ++ expressionNames (Core.lower body)
      Core.Module _ declarations -> concatMap declarationNames declarations
      Core.Apply f x -> expressionNames f ++ expressionNames x
      Core.Associate p r -> expressionNames p ++ expressionNames r
      Core.Collect h cs -> concatMap expressionNames (h:cs)
      Core.Choice xs -> concatMap expressionNames xs
      Core.Guard x c -> expressionNames x ++ expressionNames c
      Core.Not x -> expressionNames x
      Core.Select x -> expressionNames x
      Core.Share _ x y -> expressionNames x ++ expressionNames y
      Core.Import _ x -> expressionNames x
      _ -> []
    declarationNames declaration = case declaration of
      Syntax.Bind name value -> name : expressionNames (Core.lower value)
      Syntax.Namespace name children -> name : concatMap declarationNames children
      Syntax.Spread value -> expressionNames (Core.lower value)
      Syntax.AnnotatedDeclaration _ target -> declarationNames target

-- | Reconstruct an interrupted application from evaluated operands in one shared
-- lexical scope. Nominal identities must already have names in the extraction
-- scope; anonymous allocation cannot be represented by replaying @new@.
-- Pending named results are passed as ordinary module-reader closures. A
-- closure is a value even while its private binding remains unfinished.
prepareSourceSharing :: Monad m => Work -> Evaluation m ()
prepareSourceSharing work = State.modify' (\state -> state
  { sourceSharedWork = Map.fromList [(origin,target) | (origin,targets) <- Map.toList grouped,
      length targets > 1, target:_ <- [targets], null (occurrences target),
      all ((== semanticWork target) . semanticWork) targets] })
  where
    grouped = Map.fromListWith (++) [(origin,[target]) | (origin,target) <- occurrences work]
    occurrences node = case node of
      BindingOccurrence origin _ target -> (origin,target) : occurrences target
      Evaluated value -> valueOccurrences value
      StrictOperands operands target -> concatMap occurrences (strictSourcePrerequisites operands target ++ [target])
      Application f x -> occurrences f ++ occurrences x
      Alternatives members -> concatMap occurrences members
      ConstructCloud members -> concatMap occurrences members
      ConstructRow key result -> occurrences key ++ occurrences result
      Precipitation target -> occurrences target
      Complement target -> occurrences target
      Guarded target condition -> occurrences target ++ occurrences condition
      Scoped _ target -> occurrences target
      Shared bindings body saved -> concatMap (occurrences . snd) bindings
        ++ capturedOccurrences (usedCapture (Core.Choice []) body saved)
      ModuleExports _ _ keys saved -> concatMap (occurrences . bindingWork saved . Source . pure) keys
        ++ occurrences (bindingWork saved SpreadExports)
      Deferred expression saved -> capturedOccurrences (usedCapture (Core.Choice []) expression saved)
    capturedOccurrences saved = concatMap (concatMap valueOccurrences) (envElems saved)
      ++ concat [occurrences pending | (key,pending) <- Map.toList (pendingBindings saved),
           not (privateAllocation key pending)]
    -- A frozen allocation is executed only inside its original guard. Hoisting
    -- a naked @new@ into a module-reader thunk would evaluate it on readback
    -- before that guard succeeds. Share the enclosing guarded occurrence instead.
    privateAllocation (Generated identifier) (BindingOccurrence _ [] (Deferred Core.New saved)) =
      identifier < 0 && saved == emptyEnvironment
    privateAllocation _ _ = False
    valueOccurrences value = case value of
      RuleGuard _ result -> valueOccurrences result
      ProducedEvidence facts result -> valueOccurrences result ++ concatMap valueOccurrences (requirementValues facts)
      OwnedGuard facts result -> valueOccurrences result ++ concatMap valueOccurrences (requirementValues facts)
      ContextualValue contexts result -> valueOccurrences result ++ concatMap occurrences contexts
      Solved bindings result -> valueOccurrences result ++ concatMap (valueOccurrences . snd) bindings
      Restricted conditions result -> valueOccurrences result ++ concat [valueOccurrences a ++ valueOccurrences b | (a,b) <- conditions]
      Rule input output saved -> capturedOccurrences (usedCapture input output saved)
      Row key result -> valueOccurrences key ++ valueOccurrences result
      Cloud members -> concatMap valueOccurrences members
      Operation _ operands -> concatMap valueOccurrences operands
      Sealed interface -> valueOccurrences interface
      _ -> []

sourceThunk :: Monad m => [String] -> Int -> Evaluation m Syntax.Expression -> Evaluation m (Maybe Syntax.Expression)
sourceThunk occupied origin produce = do
  state <- State.get
  case Map.lookup origin (sourceThunkReferences state) of
    Just reference -> pure (Just reference)
    Nothing | Map.notMember origin (sourceSharedWork state) -> pure Nothing
    Nothing -> do
      source <- produce
      current <- State.get
      let used = occupied ++ Set.toList (reservedNames current)
            ++ map fst (sourceThunkDefinitions current)
          name = freshSourceName used
          reader = Syntax.Associate (Syntax.Introduce "ignored") (Syntax.Name ["value"])
          definition = Syntax.Apply (Syntax.Module "Saved"
            [Syntax.Bind "value" source,Syntax.Bind "reader" reader]) (Syntax.Text "reader")
          reference = Syntax.Apply (Syntax.Name [name]) (Syntax.Number 0)
      State.put current
        { sourceThunkReferences = Map.insert origin reference (sourceThunkReferences current)
        , sourceThunkDefinitions = sourceThunkDefinitions current ++ [(name,definition)] }
      pure (Just reference)

wrapSourceThunks :: Monad m => Syntax.Expression -> Evaluation m Syntax.Expression
wrapSourceThunks body = do
  definitions <- sourceThunkDefinitions <$> State.get
  pure (foldr (\(name,definition) result -> Syntax.Apply
    (Syntax.Associate (Syntax.Introduce name) result) definition) body definitions)

reconstructLookupIn :: [([String], [Value])] -> SavedLookup -> Either String Syntax.Expression
reconstructLookupIn bindings saved = bounded (reconstructLookupInAction bindings saved)

reconstructLookupInProfiled :: [([String], [Value])] -> SavedLookup -> (Either String Syntax.Expression, Profile.Profile)
reconstructLookupInProfiled bindings saved = boundedProfiled (reconstructLookupInAction bindings saved)

-- | Source scopes are conjunctions. Once an enclosing source scope emits an
-- application obligation, repeating that identical obligation in a descendant
-- adds no information. This is relative entailment, not ownership inference:
-- evaluation and independently demanded requirements remain untouched.
-- Each branch receives its own immutable ancestor list. Captures and sharing
-- boundaries are left intact because their source can execute outside that
-- ancestry. Only outer value wrappers are simplified, never fields or captures.
-- The traversal descends finite Work and consumes the common budget.
reconstructionWork :: Monad m => [Work] -> Work -> Evaluation m Work
reconstructionWork inherited work = do
  tick
  let recur = reconstructionWork inherited
      value current = case current of
        RuleGuard count result -> RuleGuard count (value result)
        ProducedEvidence facts result -> producedEvidence facts (value result)
        OwnedGuard facts result -> ownedGuard facts (value result)
        ContextualValue contexts result -> withApplicationContexts
          (filter (`notElem` inherited) contexts) (value result)
        Solved bindings result -> Solved bindings (value result)
        Restricted conditions result -> Restricted conditions (value result)
        _ -> current
  case work of
    Evaluated current -> pure (Evaluated (value current))
    Scoped saved target -> do
      let contexts = remainingApplicationContexts saved
          retained = filter (`notElem` inherited) contexts
          stripped = if null retained then envDelete ApplicationContexts saved
            else envPending ApplicationContexts (ConstructCloud retained) saved
      Scoped stripped <$> reconstructionWork (List.nub (inherited ++ contexts)) target
    StrictOperands operands target -> StrictOperands <$> mapM (\(proof,snapshot) -> (,) <$> recur proof <*> recur snapshot) operands <*> recur target
    Application function argument -> Application <$> recur function <*> recur argument
    Alternatives members -> Alternatives <$> mapM recur members
    ConstructCloud members -> ConstructCloud <$> mapM recur members
    ConstructRow key result -> ConstructRow <$> recur key <*> recur result
    Precipitation target -> Precipitation <$> recur target
    Complement target -> Complement <$> recur target
    Guarded target condition -> do
      result <- recur target
      predicate <- recur condition
      pure (case predicate of Evaluated (Cloud []) -> result; _ -> Guarded result predicate)
    _ -> pure work

reconstructLookupInAction :: Monad m => [([String], [Value])] -> SavedLookup -> Evaluation m Syntax.Expression
reconstructLookupInAction bindings (SavedLookup originalWork scope) = do
  registerBindings bindings
  work <- reconstructionWork (remainingApplicationContexts scope) originalWork
  State.modify' (\state -> state { reservedNames = Set.union (reservedNames state)
    (Set.fromList (workBinderNames work)) })
  -- This package is reconstruction machinery, not a conjunction of operands.
  -- Alternative-local facts must stay inside their branch: normalizing the
  -- package as one relation would make incompatible branch contexts conditional
  -- array rows and could conjoin independent alternatives.
  let packaged = scopeResult scope (Cloud
        [Row (IntegerValue index) (resolve scope value)
          | (index,value) <- zip [0..] (workValues work)])
  names <- logicalScope packaged
  prepareSourceSharing work
  body <- workSource work names packaged >>= wrapSourceThunks
  pure (bindLogicalScope names body)
  where
    workSource targetWork occupied value = case value of
      ContextualValue contexts result -> do
        body <- workSource targetWork occupied result
        retainedContextSource occupied contexts body
      Solved equations result -> do
        body <- workSource targetWork occupied result
        tests <- mapM (\(identifier,target) -> equalitySource occupied (Logical identifier,target)) equations
        pure (Syntax.Guard body (Syntax.Not (Syntax.Select (Syntax.Choice (map Syntax.Not tests)))))
      Restricted conditions result -> do
        body <- workSource targetWork occupied result
        tests <- mapM (equalitySource occupied) conditions
        pure (Syntax.Guard body (Syntax.Not (Syntax.Select (Syntax.Choice tests))))
      Cloud members -> do
        let operands = [operand | Row _ operand <- members]
            expected = [IntegerValue index | index <- [0..toInteger (length (workValues targetWork)) - 1]]
        if rowKeys members /= Just expected then reject "invalid stopped computation operand representation" else do
          (source,remaining) <- emit occupied targetWork operands
          if null remaining then pure source else reject "unused stopped computation operands"
      _ -> reject "invalid stopped computation context"
    emit occupied node operands = case (node,operands) of
      (BindingOccurrence origin _ target,_) -> do
        let count = length (workValues target)
        thunk <- sourceThunk occupied origin (sourceWork occupied target)
        case thunk of
          Just reference -> pure (reference,drop count operands)
          Nothing -> do
            references <- sourceOccurrences <$> State.get
            case Map.lookup origin references of
              Just reference -> pure (reference,drop count operands)
              Nothing -> emit occupied target operands
      (Evaluated _,value:remaining) -> do
        source <- sourceIn occupied value
        pure (source,remaining)
      (StrictOperands prerequisites target,_) -> do
        (arguments,afterArguments) <- emitMany occupied
          (strictSourcePrerequisites prerequisites target) operands
        (body,remaining) <- emit occupied target afterArguments
        source <- strictSource occupied arguments body
        pure (source,remaining)
      (Application function argument,_) -> do
        (functionSource,afterFunction) <- emit occupied function operands
        (argumentSource,remaining) <- emit occupied argument afterFunction
        pure (Syntax.Apply functionSource argumentSource,remaining)
      (Alternatives alternatives,_) -> do
        (sources,remaining) <- emitMany occupied alternatives operands
        pure (Syntax.Select (Syntax.Choice sources),remaining)
      (ConstructCloud members,_) -> do
        (sources,remaining) <- emitMany occupied members operands
        pure (Syntax.Choice sources,remaining)
      (ConstructRow key result,_) -> do
        (keySource,afterKey) <- emit occupied key operands
        (valueSourceExpression,remaining) <- emit occupied result afterKey
        pure (Syntax.Associate keySource valueSourceExpression,remaining)
      (Precipitation operand,_) -> do
        (source,remaining) <- emit occupied operand operands
        pure (Syntax.Select source,remaining)
      (Complement operand,_) -> do
        (source,remaining) <- emit occupied operand operands
        pure (Syntax.Not source,remaining)
      (Guarded target condition,_) -> do
        (targetSource,afterTarget) <- emit occupied target operands
        (conditionSource,remaining) <- emit occupied condition afterTarget
        pure (Syntax.Guard targetSource conditionSource,remaining)
      (Scoped _ target,context:remaining) -> do
        (source,afterTarget) <- emit occupied target remaining
        if context == Cloud [] then pure (source,afterTarget) else do
          condition <- sourceIn occupied context
          pure (Syntax.Guard source condition,afterTarget)
      (ModuleExports boundary name keys captured,_) -> do
        before <- sourceOccurrences <$> State.get
        (declarations,remaining) <- foldM (\(declarations,remaining) key -> do
          let memberWork = bindingWork captured (Source [key])
          (source,rest) <- emit occupied memberWork remaining
          registerSourceOccurrence captured key
          pure (declarations ++ [Syntax.Bind key source],rest)) ([],operands) keys
        (spreads,afterSpreads) <- if envMember SpreadExports captured then do
          (source,rest) <- emit occupied (bindingWork captured SpreadExports) remaining
          pure ([Syntax.Spread source],rest)
          else pure ([],remaining)
        State.modify' (\state -> state { sourceOccurrences = before })
        pure (exportSource boundary name (declarations ++ spreads), afterSpreads)
      (Deferred expression captured,_) -> do
        let captures = usedCapture (Core.Choice []) expression captured
            count = length (environmentValues captures)
            (values,remaining) = splitAt count operands
        environment <- restoreCaptures captures values
        source <- futureSource occupied environment Map.empty Map.empty expression
        pure (source,remaining)
      (Shared bindingsToShare body captured,_) -> do
        reserved <- reservedNames <$> State.get
        let used = Set.toList reserved ++ occupied
        (computations,afterComputation) <- emitMany used (map snd bindingsToShare) operands
        thunks <- sourceThunkDefinitions <$> State.get
        let captures = foldr (envDelete . Generated . fst) (usedCapture (Core.Choice []) body captured) bindingsToShare
            count = length (environmentValues captures)
            (values,remaining) = splitAt count afterComputation
            binders = sourceNames (map fst thunks ++ used) (length bindingsToShare)
            shared = Map.fromList [(identifier,Syntax.Select (Syntax.Name [binder]))
              | ((identifier,_),binder) <- zip bindingsToShare binders]
        environment <- restoreCaptures captures values
        bodySource <- futureSource (binders ++ used) environment Map.empty shared body
        pure (foldr (\(binder,computationSource) target ->
          Syntax.Apply (Syntax.Associate (Syntax.Introduce binder) target)
            (Syntax.Choice [computationSource])) bodySource (zip binders computations),remaining)
      _ -> reject "missing stopped computation operand"
    emitMany _ [] operands = pure ([],operands)
    emitMany occupied (node:nodes) operands = do
      (source,remaining) <- emit occupied node operands
      (rest,afterRest) <- emitMany occupied nodes remaining
      pure (source:rest,afterRest)
    restoreCaptures captures values = do
      let restore [] remaining = if null remaining then Just [] else Nothing
          restore ((key,old):entries) remaining = do
            let (current,rest) = splitAt (length old) remaining
            if length current /= length old then Nothing
              else ((key,current):) <$> restore entries rest
      let successfulCount = sum (map length (envElems captures))
      restored <- maybe (rejectWith ImplementationError "missing deferred computation captures") (pure . envFromList)
        (restore (envToList captures) (take successfulCount values))
      pure restored { pendingBindings = pendingBindings captures }
    equalitySource occupied (left,right) = do
      key <- sourceIn occupied left
      input <- sourceIn occupied right
      pure (Syntax.Apply (Syntax.Associate key (Syntax.Choice [])) input)

-- | Reconstruction is relative to the extraction scope. Existing nominal names
-- are references, never UUID literals or fresh allocation replay.
reconstructValueIn :: [([String], [Value])] -> Value -> Either String Syntax.Expression
reconstructValueIn bindings value = bounded (reconstructValueInAction bindings value)

reconstructValueInProfiled :: [([String], [Value])] -> Value -> (Either String Syntax.Expression, Profile.Profile)
reconstructValueInProfiled bindings value = boundedProfiled (reconstructValueInAction bindings value)

reconstructValueInAction :: Monad m => [([String], [Value])] -> Value -> Evaluation m Syntax.Expression
reconstructValueInAction bindings value = do
  registerBindings bindings
  valueSource value

-- | Extraction references start at a lexical binding. Identifier keys may use
-- dotted names; other string keys require ordinary relation application. Check
-- identifiers with the shared parser so reserved words and lexical rules cannot
-- drift between inspection and source input.
--
-- >>> fmap Syntax.renderExpression (referenceSource ["fooProof", "proof of foo"])
-- Right "(fooProof \"proof of foo\")"
-- >>> fmap Syntax.renderExpression (referenceSource ["Tools", "tag"])
-- Right "Tools.tag"
referenceSource :: [String] -> Either String Syntax.Expression
referenceSource [] = Left "nominal extraction reference has no lexical binding"
referenceSource (root:members)
  | sourceIdentifier root = Right (foldl member (Syntax.Name [root]) members)
  | otherwise = Left "nominal extraction reference has an invalid lexical binding"
  where
    member (Syntax.Name path) key | sourceIdentifier key = Syntax.Name (path ++ [key])
    member target key = Syntax.Apply target (Syntax.Text key)

-- Keep declaration keys and nominal references on the parser's lexical rules.
sourceIdentifier :: String -> Bool
sourceIdentifier name = case Parser.parseExpression "source-identifier" name of
  Right (Syntax.Name [parsed]) -> parsed == name
  _ -> False

-- | Exact raw leaves and context-free constant readers name existing logical
-- identities. Reader aliases use an ordinary application to the inert empty
-- cloud; discovering them never executes user code. Direct references take
-- precedence, and the first reader path in deterministic traversal order wins.
logicalReferences :: [([String], [Value])] -> Map.Map Int Syntax.Expression
logicalReferences bindings = Map.union
  (Map.fromList [(identifier,reference) | (identifier,reference,False) <- entries])
  (Map.fromListWith (flip const) [(identifier,reference) | (identifier,reference,True) <- entries])
  where
    entries = concat [leaves path value | (path,[value]) <- bindings]
    leaves path (Logical identifier) = emit path identifier False
    leaves path (Sealed interface) = leaves path interface
    leaves path (Cloud members)
      | Just keys <- mapM key members, length keys == length (List.nub keys) =
          concat [leaves (path ++ [name]) value | Row (StringValue name) value <- members]
    leaves path value | Just identifier <- constantLogicalReader value = emit path identifier True
    leaves _ _ = []
    emit path identifier reader = case referenceSource path of
      Right reference -> [(identifier,if reader then Syntax.Apply reference (Syntax.Choice []) else reference,reader)]
      Left _ -> []
    key (Row (StringValue name) _) = Just name
    key _ = Nothing

-- A constant reader must return exactly the captured identity for every input.
-- Full captures can retain a shadowed source name or latent local requirements,
-- so raw Rule shape alone is not a proof. Reject all semantic context and any
-- pending work relevant to the returned identity; do not unwrap conditional
-- values or solve conditions in order to manufacture an alias.
constantLogicalReader :: Value -> Maybe Int
constantLogicalReader (Rule (Core.Introduce formal) output captured) = do
  key <- case output of
    Core.Name path@(root:_) | root /= formal -> Just (Source path)
    Core.Local identifier -> Just (Generated identifier)
    _ -> Nothing
  let semantic = contextEnvironment captured
  if Map.null (successfulBindings semantic) && Map.null (pendingBindings semantic)
      && Map.notMember key (pendingBindings captured) then pure () else Nothing
  identifier <- case envLookup key captured of
    Just [Logical current] -> Just current
    _ -> Nothing
  if null (callableContext captured (Logical identifier)) then Just identifier else Nothing
constantLogicalReader _ = Nothing

-- Recognize only the same inert reader used by extraction aliases. Looking up
-- a captured function follows exact raw paths, never conditional alternatives.
-- Enclosing formals and generated shared binders take precedence over captures.
-- This finite path walk permits source reduction without running a future body.
capturedConstantReader :: Environment -> Map.Map String String
  -> Map.Map Int Syntax.Expression -> Core.Expression -> Maybe Int
capturedConstantReader captured renamed shared function = do
  value <- lookupFunction function
  constantLogicalReader value
  where
    lookupFunction expression = case expression of
      Core.Name path@(root:_) | Map.notMember root renamed -> lookupPath path
      Core.Local identifier | Map.notMember identifier shared -> lookupKey (Generated identifier)
      -- Non-identifier extraction members use literal string selection rather
      -- than dotted names. Follow only the same exact unique-key interfaces.
      Core.Apply target (Core.Text member) -> lookupFunction target >>= descend [member]
      _ -> Nothing
    lookupKey bindingKey
      | Map.member bindingKey (pendingBindings captured) = Nothing
      | otherwise = case envLookup bindingKey captured of Just [value] -> Just value; _ -> Nothing
    lookupPath path
      | envMember (Source path) captured = lookupKey (Source path)
      | root:members <- path = lookupKey (Source [root]) >>= descend members
      | otherwise = Nothing
    descend [] value = Just value
    descend members (Sealed interface) = descend members interface
    descend (name:rest) (Cloud members) = do
      keys <- mapM key members
      if length keys == length (List.nub keys) then pure () else Nothing
      value <- case [result | Row (StringValue member) result <- members, member == name] of
        [result] -> Just result
        _ -> Nothing
      descend rest value
    descend _ _ = Nothing
    key (Row (StringValue name) _) = Just name
    key _ = Nothing

registerBindings :: Monad m => [([String], [Value])] -> Evaluation m ()
registerBindings bindings = State.modify' (\state -> state
  { externalLogicalReferences = logicalReferences bindings
  , symbolNames = if coreSelectionOnly state
      then Map.fromList [(identifier,path) | (path,[Symbol identifier]) <- bindings]
      else Map.fromList (concat [concatMap (namedSymbols path) members | (path, members) <- bindings]),
    reservedNames = Set.union (reservedNames state) (Set.fromList [root | (root:_,_) <- bindings]) })


-- Nominal metadata names an already allocated identity even when its enclosing
-- computation is unfinished. It does not certify a completed logical alias.
namedSymbols :: [String] -> Value -> [(UUID.UUID,[String])]
namedSymbols path (Symbol identifier) = [(identifier, path)]
namedSymbols path (Sealed interface) = namedSymbols path interface
namedSymbols path (Cloud members) = concat
  [namedSymbols (path ++ [name]) member | Row (StringValue name) member <- members]
namedSymbols path (RuleGuard _ result) = namedSymbols path result
namedSymbols path (ProducedEvidence _ result) = namedSymbols path result
namedSymbols path (OwnedGuard _ result) = namedSymbols path result
namedSymbols path (ContextualValue _ result) = namedSymbols path result
namedSymbols path (Solved _ result) = namedSymbols path result
namedSymbols path (Restricted _ result) = namedSymbols path result
namedSymbols _ _ = []


-- Known extraction paths from an unfinished module are metadata, not a partial
-- successful module value. They let an allocated nominal be named without
-- replaying allocation or claiming its sibling computations have completed.
inspectionBindings :: Environment -> [([String],[Value])]
inspectionBindings environment =
  [(name,values) | (Source name,values) <- envToList environment,
    Map.notMember (Source name) (pendingBindings environment)]
  ++ [(path,[Symbol identifier])
      | (Source name,work) <- Map.toList (pendingBindings environment),
        (candidate,values) <- pendingPaths name work, value <- values,
        (identifier,path) <- namedSymbols candidate value]
  where
    pendingPaths path work = case work of
      BindingOccurrence _ _ target -> pendingPaths path target
      ModuleExports _ _ keys captured -> concatMap (memberPath path captured) keys
        ++ concatMap (spreadPaths path) (envFind [] SpreadExports captured)
      ConstructCloud members -> concatMap (pendingPaths path) members
      ConstructRow (Evaluated (StringValue key)) result -> pendingPaths (path ++ [key]) result
      Evaluated value -> [(path,[value])]
      Alternatives alternatives -> concatMap (pendingPaths path) alternatives
      Scoped _ target -> pendingPaths path target
      _ -> []
    spreadPaths path value = case value of
      ProducedEvidence facts target -> [(name,map (producedEvidence facts) values)
        | (name,values) <- spreadPaths path target]
      OwnedGuard facts target -> [(name,map (ownedGuard facts) values)
        | (name,values) <- spreadPaths path target]
      Row (StringValue key) result -> [(path ++ [key],[result])]
      Cloud members -> concatMap (spreadPaths path) members
      Sealed interface -> spreadPaths path interface
      ContextualValue contexts interface -> [(name,map (ContextualValue contexts) values)
        | (name,values) <- spreadPaths path interface]
      Solved assignments interface -> [(name,map (Solved assignments) values)
        | (name,values) <- spreadPaths path interface]
      Restricted conditions interface -> [(name,map (Restricted conditions) values)
        | (name,values) <- spreadPaths path interface]
      _ -> []
    memberPath path captured key = case Map.lookup (Source [key]) (pendingBindings captured) of
      Just work -> pendingPaths (path ++ [key]) work
      Nothing -> [(path ++ [key],envFind [] (Source [key]) captured)]

-- | Reconstruct alternative results inside one lexical allocation scope.
-- This preserves correlations carried by variables shared between alternatives.
reconstructValuesIn :: [([String], [Value])] -> [Value] -> Either String Syntax.Expression
reconstructValuesIn bindings values = bounded (reconstructValuesInAction bindings values)

reconstructValuesInProfiled :: [([String], [Value])] -> [Value] -> (Either String Syntax.Expression, Profile.Profile)
reconstructValuesInProfiled bindings values = boundedProfiled (reconstructValuesInAction bindings values)

reconstructValuesInAction :: Monad m => [([String], [Value])] -> [Value] -> Evaluation m Syntax.Expression
reconstructValuesInAction bindings values = do
  registerBindings bindings
  names <- logicalScope (Cloud values)
  prepareSourceSharing (Evaluated (Cloud values))
  body <- case values of
    [value] -> sourceIn names value
    _ -> Syntax.Select . Syntax.Choice <$> mapM (sourceIn names) values
  shared <- wrapSourceThunks body
  pure (bindLogicalScope names shared)

hasLogicalContext :: Value -> Bool
hasLogicalContext value = not (null (unresolved emptyEnvironment value))
  where
    unresolved scope current = case current of
      Solved bindings result -> unresolved (envUnion
        (envFromList [(LogicalBinding identifier,[target]) | (identifier,target) <- bindings]) scope) result
      ProducedEvidence facts result -> unresolved scope result ++
        concatMap (unresolved scope . resolve scope) (requirementValues facts)
      OwnedGuard facts result -> unresolved scope result ++
        concatMap (unresolved scope . resolve scope) (requirementValues facts)
      ContextualValue contexts result -> unresolved scope result ++
        concatMap (concatMap (unresolved scope) . workValues) contexts
      Restricted conditions result -> unresolved scope result ++
        concat [unresolved scope left ++ unresolved scope right | (left,right) <- conditions]
      Row left right -> unresolved scope left ++ unresolved scope right
      Cloud members -> concatMap (unresolved scope) members
      Logical identifier -> case resolve scope current of
        Logical same | same == identifier -> [identifier]
        target -> unresolved scope target
      _ -> logicalIds (resolve scope current)

-- | Reconstruct closed data and scoped closures. Nominal values require the
-- extraction-scope variant; runtime constructors refuse rather than invent names.
reconstructValue :: Value -> Either String Syntax.Expression
reconstructValue = bounded . valueSource

-- Module compilation stores successful and pending declarations separately.
-- Sealing retains their shared finite logical context; ordinary import freshens
-- that whole context once while preserving existing nominal identities.
bindProgram :: Monad m => Syntax.Program -> Evaluation m Environment
bindProgram (Syntax.Program declarations) = fst <$> bindDeclarations emptyEnvironment declarations

bindDeclarations :: Monad m => Environment -> [Syntax.Declaration] -> Evaluation m (Environment, [Value])
bindDeclarations initial = bindDeclarationsFrom (envDelete SpreadExports initial) []

-- Namespace reopening retains declaration history separately from its public
-- relation. Export shape cannot identify which members were lexical bindings.
bindDeclarationsFrom :: Monad m => Environment -> [String] -> [Syntax.Declaration] -> Evaluation m (Environment, [Value])
bindDeclarationsFrom initial priorNames declarations = do
  (environment, names) <- foldM bind (initial, priorNames) declarations
  retained <- concatMapM (\key -> concatMapM
    (refineExport environment . Row (StringValue key) . resolve environment)
    (envFind [] (Source [key]) environment)) names
  spreadMembers <- concatMapM (interfaceMembers . resolve environment)
    (envFind [] SpreadExports environment)
  spreads <- concatMapM (refineExport environment) spreadMembers
  pure (environment, List.nub (retained ++ spreads))
  where
    bind (environment, names) declaration = do
      tick
      case declaration of
        Syntax.Bind name expression -> do
          result <- inspectTail environment (Core.lower expression)
          values <- mapM materialize (knownValues result)
          -- An enclosing name is shadowed by the first explicit declaration;
          -- only preceding declarations in this body accumulate. Export-only
          -- spread contributions never participate in lexical accumulation.
          let previous = if name `elem` names then envFind [] (Source [name]) environment else []
              earlier
                | name `elem` names = case Map.lookup (Source [name]) (pendingBindings environment) of
                    Just old -> [old]
                    Nothing -> map Evaluated previous
                | otherwise = []
              combined = List.nub (previous ++ values)
          state <- State.get
          let origin = nextLogical state
              originated = (envDelete (NamespaceDefinition name) environment)
                { bindingOrigins = Map.insert (Source [name]) origin (bindingOrigins environment) }
          State.put state { nextLogical = origin + 1 }
          let next = envInsert (Source [name]) combined originated
              inputs = expressionLogicalIds environment (Core.lower expression)
              dependencies = List.nub (if null inputs then concatMap logicalIds values else inputs)
              required = case result of
                CallInspection worlds _ | not (null dependencies) -> retainRefinement dependencies worlds next
                _ -> next
              support = List.nub (dependencies ++ occurrenceSupport (inspectionWork result)
                ++ concatMap occurrenceSupport earlier)
              stored = case withoutCallWorlds result of
                CompleteInspection _ | Just target <- negativeRecheck result, null earlier ->
                  envPending (Source [name]) (BindingOccurrence origin support target) required
                CompleteInspection _ | not (any pending earlier) -> required
                _ -> envPending (Source [name]) (BindingOccurrence origin support
                  (alternativeWork (earlier ++ [inspectionWork result]))) required
          updated <- refreshBindings stored
          pure (updated, List.nub (names ++ [name]))
        Syntax.Namespace name children -> do
          let previous = if name `elem` names
                then Map.lookup (NamespaceDefinition name) (pendingBindings environment)
                else Nothing
              (priorKeys, scope) = case previous of
                Just (ModuleExports NamespaceBoundary _ keys saved) ->
                  let local key _ = case key of
                        Source [identifier] -> identifier `elem` keys
                        Source _ -> False
                        Generated _ -> False
                        NamespaceDefinition identifier -> identifier `elem` keys
                        ModuleScope -> False
                        _ -> True
                  in (keys, envUnion (envFilter local saved) environment)
                _ -> ([], envDelete SpreadExports environment)
          (childScope, members) <- bindDeclarationsFrom scope priorKeys children
          let keys = List.nub (priorKeys ++ declarationKeys children)
              unfinished = moduleUnfinished keys childScope
              value = Cloud (List.nub members)
              work = ModuleExports NamespaceBoundary name keys childScope
              saved = envPending (NamespaceDefinition name) work environment
          pure (if unfinished then envPending (Source [name]) work saved
                else envInsert (Source [name]) [value] saved,
            List.nub (names ++ [name]))
        Syntax.Spread expression -> do
          result <- inspectTail environment (Core.lower expression)
          -- Validate known contributions without projecting away arbitrary keys.
          _ <- concatMapM interfaceMembers (knownValues result)
          state <- State.get
          let origin = nextLogical state
              prior = if envMember SpreadExports environment then [bindingWork environment SpreadExports] else []
              combined = alternativeWork (prior ++ [inspectionWork result])
              support = List.nub (expressionLogicalIds environment (Core.lower expression)
                ++ occurrenceSupport combined)
              originated = environment { bindingOrigins = Map.insert SpreadExports origin (bindingOrigins environment) }
          State.put state { nextLogical = origin + 1 }
          resumed <- resumeWork environment combined
          let stored = case withoutCallWorlds resumed of
                CompleteInspection _ -> envInsert SpreadExports (reifiedKnownValues resumed) originated
                _ -> envPending SpreadExports (BindingOccurrence origin support (inspectionWork resumed)) originated
          pure (stored, names)
        Syntax.AnnotatedDeclaration _ target -> bind (environment, names) target
    pending Evaluated {} = False
    pending (Alternatives members) = any pending members
    pending _ = True

single :: Monad m => [Value] -> Evaluation m Value
single values = do
  normalized <- concatMapM (normalizeContext emptyEnvironment) values
  case List.nub (map project normalized) of
    [value] | not (null (logicalIds value)) -> reject "strict value-only API cannot retain a logical context"
            | otherwise -> pure value
    [] -> reject "I/O computation produced no request or result"
    _ -> reject "ambiguous I/O: multiple results require an explicit branch policy"

evaluate :: Monad m => Environment -> Core.Expression -> Evaluation m [Value]
evaluate environment expression = do
  case envLookup Required environment of
    Just [] -> pure []
    Just contexts -> do
      let lexical = envDelete Required environment
      if independent lexical expression then do
        outputs <- evaluateBare lexical expression
        fmap List.nub $ concatMapM (\context -> do
          scopes <- admit lexical context
          concatMapM (\scope -> concatMapM (attach scope) outputs) scopes) contexts
      else do
        allocating <- mayAllocate lexical expression
        if allocating && length contexts > 1 then sharedConstruction environment lexical contexts expression
        else fmap (List.nub . concat) $ mapM (\context -> do
          scopes <- admit lexical context
          fmap concat (mapM (\scope -> map (scopeResult scope) <$> evaluateBare scope expression) scopes)) contexts
    Nothing -> evaluateBare environment expression

-- | Distribute construction over immutable logical worlds without replaying its
-- source occurrences. Each child expression is evaluated once with the joint
-- context; only saved values are then combined. Recursion descends finite syntax.
-- Dependent calls that themselves allocate are refused: duplicating their body
-- per world, or replaying a positional effect trace, would change nominal identity.
sharedConstruction :: Monad m => Environment -> Environment -> [Value] -> Core.Expression -> Evaluation m [Value]
sharedConstruction environment lexical contexts expression = do
  outputs <- case expression of
    Core.Choice _ -> evaluateBare environment expression
    Core.Associate input _ | not (binds input) -> evaluateBare environment expression
    Core.Guard {} | Just (input, _) <- guardedAssociation expression, binds input ->
      evaluateBare environment expression
    Core.Guard target condition -> do
      admitted <- evaluate environment condition
      scopes <- concatMapM (admit lexical) admitted
      if null scopes then pure [] else
        evaluate (envInsert Required [scopeResult scope (Cloud []) | scope <- scopes] lexical) target
    Core.Share identifier computation body -> do
      values <- evaluate environment computation
      evaluate (envInsert (Generated identifier) values environment) body
    Core.Select operand -> do
      values <- evaluate environment operand
      concatMapM (precipitate lexical) values
    Core.Apply function argument -> do
      -- Construct operands once under the joint worlds, then inspect the actual
      -- callable values. A higher-order expression need not be statically
      -- stable even when the relation it returns cannot allocate.
      functions <- evaluate environment function >>= literalUnique
      arguments <- evaluate environment argument >>= literalUnique
      allocating <- or <$> mapM callableMayAllocate functions
      if allocating then rejectStop AllocationDependency "allocation in a call under distinct logical contexts requires structural occurrence sharing"
        else fmap (List.nub . concat) $ sequence
          [apply f a | f <- functions, a <- arguments]
    Core.Not condition -> do
      admitted <- evaluate environment condition
      scopes <- negateResults lexical admitted
      pure [scopeResult scope (Cloud []) | scope <- scopes]
    Core.Name _ -> evaluateBare lexical expression
    Core.Local _ -> evaluateBare lexical expression
    _ -> rejectStop AllocationDependency "allocation under distinct required contexts needs structural occurrence sharing"
  fmap List.nub $ concatMapM (\context -> do
    scopes <- admit lexical context
    concatMapM (\scope -> concatMapM (attach scope) outputs) scopes) contexts

-- | Exact finite projection across every admitted body world. Each clause is
-- evaluated once per immutable prefix world, retaining joint substitutions.
-- Syntax and finite alternative lists decrease at each traversal; all recursive
-- semantic work consumes the common budget. No domain enumeration is attempted.
-- An open projection, outer parameter or unresolved computation keeps the entire
-- quantified expression suspended, rather than packaging an existential witness.
evaluateCollect :: Monad m => Environment -> Core.Expression -> [Core.Expression] -> Evaluation m [Value]
evaluateCollect environment headExpression conditions = do
  checkCollectionHead headExpression
  let whole = Core.Collect headExpression conditions
  -- Pending captures may hide allocation even when no successful value is
  -- visible yet. Reuse the matching traversal, which follows those captures
  -- conservatively, before permitting a replayable whole-collection residual.
  allocating <- matchingMayAllocate environment whole
  if allocating then rejectStop UnsupportedNormalization "collection with allocating computations remains unresolved" else pure ()
  let captures = environmentValues (usedCapture (Core.Choice []) whole environment)
  if all (null . logicalIds . bare . resolve environment) captures then pure () else
    rejectStop UnsupportedNormalization "collection depends on unresolved outer parameters"
  (prepared, lexical) <- foldM prepare ([],environment) conditions
  worlds <- foldM require [lexical] prepared
  members <- concatMapM projectWorld worlds
  (:[]) <$> materialize (Cloud (List.nub members))
  where
    -- Admission has already checked closed disequalities with literal equality.
    -- Their retained proof records do not constitute an unresolved obligation.
    resolvedRestrictions scope = all (\(a,b) ->
      null (logicalIds (resolve scope a) ++ logicalIds (resolve scope b)))
      (contextRestrictions scope)
    prepare (completed,scope) condition = do
      let later = concatMap expressionLocalNames (drop (length completed + 1) conditions)
          placeholders = envFromList [(Source [name],[Cloud []]) | name <- later]
          references = usedCapture (Core.Choice []) condition placeholders
          current = expressionLocalNames condition
      if any (\name -> name `notElem` current && envMember (Source [name]) references) later
        then reject "collection clause references a local introduced by a later clause"
        else pure ()
      (target,next) <- preparePatternGuard scope condition
      pure (completed ++ [target],next)
    require worlds condition = concatMapM (\scope -> do
      answers <- evaluate scope condition
      concatMapM (admit scope) answers) worlds
    projectWorld scope = do
      -- Retained disequalities need a satisfiability procedure before their
      -- existence can justify a completed set. Never substitute a witness.
      if resolvedRestrictions scope then pure () else
        rejectStop UnsupportedNormalization "collection body retains unresolved restrictions"
      values <- evaluate scope headExpression
      concatMapM (\value -> do
        branches <- admit scope value
        concatMapM (\branch -> do
          let projected = resolve branch (bare value)
          if resolvedRestrictions branch && null (logicalIds projected)
            then (:[]) <$> materialize projected
            else rejectStop UnsupportedNormalization "collection image is not proved finite") branches) values

-- | Projection reads comprehension locals; only body clauses introduce them.
-- Validate before reconstruction too, so malformed deferred source cannot escape
-- as an internal missing-binder error. Nested callable binders remain local.
checkCollectionHead :: Monad m => Core.Expression -> Evaluation m ()
checkCollectionHead headExpression =
  if null (expressionLocalNames headExpression) then pure () else
    reject "collection head cannot introduce local parameters; introduce ?name in the body and reference name in the head"

evaluateBare :: Monad m => Environment -> Core.Expression -> Evaluation m [Value]
evaluateBare environment expression = do
  tick
  case expression of
    Core.Collect headExpression conditions -> evaluateCollect environment headExpression conditions
    Core.Free -> do
      state <- State.get
      State.put state { nextLogical = nextLogical state + 1 }
      pure [Logical (nextLogical state)]
    Core.Text text -> pure [StringValue text]
    Core.New -> (:[]) <$> allocate
    Core.Number number -> pure [IntegerValue number]
    Core.Name name | Map.member (Source name) (pendingBindings environment) ->
      inspectBinding environment (Source name) >>= strictInspection
    Core.Name (root:members@(_:_)) | Map.member (Source [root]) (pendingBindings environment) ->
      inspectBinding environment (Source [root]) >>= inspectMembers environment members >>= strictInspection
    Core.Name name -> case envLookup (Source name) environment of
      Just values -> concatMapM (refineStored environment) values
      Nothing | root:_:_ <- name, envMember (Source [root]) environment -> qualifiedName environment name
      Nothing -> maybe (qualifiedName environment name) (pure . pure) (builtinOperation name)
    Core.Let declarations body -> inspectTail environment (Core.Let declarations body) >>= strictInspection
    Core.Module name declarations -> inspectTail environment (Core.Module name declarations) >>= strictInspection
    Core.Import fresh target -> do
      if envMember ModuleScope environment then pure () else reject "import requires an enclosing module boundary"
      values <- evaluate environment target
      if fresh then reject "generative import requires nominal ownership support" else
        mapM importClosed values
    Core.Local identifier | Map.member (Generated identifier) (pendingBindings environment) ->
      inspectBinding environment (Generated identifier) >>= strictInspection
    Core.Local identifier -> maybe (rejectWith ImplementationError "unbound elaborator reference") pure
      (envLookup (Generated identifier) environment)
    Core.Share identifier value body -> do
      values <- evaluate environment value
      evaluate (envInsert (Generated identifier) values environment) body
    Core.Guard {} | Just (input, _) <- guardedAssociation expression, binds input ->
      constructGuardedRule environment expression
    Core.Guard _ _ -> inspectTail environment expression >>= strictInspection
    Core.Not condition -> do
      admitted <- evaluate environment condition
      scopes <- negateResults environment admitted
      pure [scopeResult scope (Cloud []) | scope <- scopes]
    Core.Choice expressions -> do
      members <- List.nub . concat <$> mapM (evaluate environment) expressions
      (:[]) <$> materialize (Cloud members)
    Core.Select operand -> do
      values <- evaluate environment operand
      fmap (List.nub . concat) $ mapM (precipitate environment) values
    Core.Associate inputPattern outputExpression
      | binds inputPattern -> constructRule environment inputPattern outputExpression
      | otherwise -> do
          keys <- evaluate environment inputPattern >>= mapM materialize
          results <- evaluate environment outputExpression >>= mapM materialize
          fmap concat $ sequence [do
            scopes <- admit environment key >>= concatMapM (`admit` result)
            pure [scopeResult scope (Row (envelopeBare key) (envelopeBare result)) | scope <- scopes]
            | key <- keys, result <- results]
    Core.Apply function argument -> do
      functions <- evaluate environment function >>= literalUnique
      arguments <- evaluate environment argument >>= literalUnique
      checkConstructedCallAllocation functions arguments
      fmap (List.nub . concat) $ sequence [apply f a | f <- functions, a <- arguments]
    Core.Introduce name -> reject ("parameter introduction ?" ++ name
      ++ " cannot be evaluated as a value; use " ++ name
      ++ " to reference an existing parameter, or free to create a fresh logical variable")
    Core.Unsupported _ -> reject "expression form is not supported by the current evaluator"

-- | Existing bootstrap names denote ordinary inert operation values. Shared
-- lookup lets literal comparison recognize the same value through a direct
-- reference or a captured alias, without invoking its interpreter.
builtinOperation :: [String] -> Maybe Value
builtinOperation name = case name of
  ["Rec", operation] | elem operation ["return", "call", "bind", "or", "run", "runWith"] -> Just (Operation ("Rec." ++ operation) [])
  ["Text", operation] | elem operation ["characters", "fromCharacters"] -> Just (Operation ("Text." ++ operation) [])
  ["Data", "source"] -> Just (Operation "Data.source" [])
  ["IO", operation] | operation `elem` operations -> Just (Operation operation [])
  _ -> Nothing
  where
    operations = ["done", "readLine", "readText", "readFile", "write", "writeLine", "writeError", "writeFile", "appendFile", "transaction", "fail"]

strictInspection :: Monad m => Inspection -> Evaluation m [Value]
strictInspection wrapped@(CallInspection _ _) = reifyInspection wrapped >>= strictInspection
strictInspection (CompleteInspection values) = pure values
strictInspection _ = reject "strict value-only API cannot execute pending work"

-- | Selection keeps the existence obligations of its cloud. The raw-cloud
-- fast path preserves large ground parser streams; wrapper admission only
-- combines immutable contexts and never re-evaluates the operand.
precipitate :: Monad m => Environment -> Value -> Evaluation m [Value]
precipitate _ (Cloud members) = literalUnique members
precipitate environment value = do
  scopes <- admit environment value
  concatMapM (\scope -> case resolve scope (bare value) of
    Cloud members -> literalUnique members >>= concatMapM (attach scope)
    _ -> reject "precipitation requires a cloud") scopes

-- Qualification traverses ordinary interface associations. The sealed wrapper
-- records import eligibility; it does not alter relational application behavior.
qualifiedName :: Monad m => Environment -> [String] -> Evaluation m [Value]
qualifiedName environment (root:members@(_:_)) = withoutProofDiagnostics $ case envLookup (Source [root]) environment of
  Nothing -> reject ("unresolved name: " ++ List.intercalate "." (root:members))
  Just roots -> do
    retained <- concatMapM (refineStored environment) roots
    foldM (\values member -> fmap (List.nub . concat)
      (mapM (`apply` StringValue member) values)) retained members
qualifiedName _ name = reject ("unresolved name: " ++ List.intercalate "." name)

importClosed :: Monad m => Value -> Evaluation m Value
importClosed value@(Sealed _) = do
  cloned <- freshenWork (Evaluated value)
  case cloned of
    Evaluated result -> pure result
    _ -> rejectWith ImplementationError "invalid module freshening result"
importClosed _ = reject "import requires a sealed module definition"

apply :: Monad m => Value -> Value -> Evaluation m [Value]
apply function argument = do
  tick
  scopes <- admit emptyEnvironment function >>= concatMapM (`admit` argument)
  fmap (List.nub . concat) $ mapM (\scope -> do
    outputs <- applyBare (resolve scope (envelopeBare function)) (resolve scope (envelopeBare argument))
    fmap concat (mapM (attach scope) outputs)) scopes

applyBare :: Monad m => Value -> Value -> Evaluation m [Value]
applyBare function argument =
  case function of
    guarded@RuleGuard {} -> inspectApply guarded argument >>= strictInspection
    ProducedEvidence facts body -> map (producedEvidence facts) <$> apply body argument
    OwnedGuard facts body -> map (producedEvidence facts) <$> apply body argument
    Sealed interface -> apply interface argument
    Row key result -> do
      scopes <- unify emptyEnvironment key argument
      if null scopes then recordProof ProvedMismatch "the association input does not match the supplied argument" else pure ()
      pure [scopeResult scope (resolve scope result) | scope <- scopes]
    Operation operation arguments -> do
      coreOnly <- coreSelectionOnly <$> State.get
      if coreOnly then rejectStop UnsupportedNormalization
        ("Core reduction leaves specialist operation " ++ operation ++ " opaque.")
        else construct operation (arguments ++ [argument])
    Rule inputPattern outputExpression environment -> do
      let lexical = activateRule inputPattern environment
      scopes <- match lexical inputPattern argument
      if null scopes then recordProof ProvedMismatch "the association input does not match the supplied argument" else pure ()
      allocating <- if length scopes > 1 then mayAllocate lexical outputExpression else pure False
      if allocating then do
        let readsParameters = referencesParameters (localNames inputPattern) outputExpression
        if readsParameters then rejectStop AllocationDependency "allocation under distinct parameter matches requires structural occurrence sharing"
        else evaluate (envInsert Required [scopeResult scope (Cloud []) | scope <- scopes] lexical) outputExpression
      else fmap (List.nub . concat) (mapM (\scope -> evaluate scope outputExpression >>= mapM materialize >>= pure . map (scopeResult scope)) scopes)
    Cloud [] -> recordProof AbsentLookup "the empty relation has no matching association" >> pure []
    Cloud members -> literalUnique members >>= fmap (List.nub . concat) . mapM (`apply` argument)
    Logical _ -> rejectStop UnresolvedApplication "application of an unresolved logical variable remains unresolved"
    _ -> recordProof InvalidOperand "the supplied callee is not a callable relation" >> pure []

construct :: Monad m => String -> [Value] -> Evaluation m [Value]
construct operation arguments = case (operation, arguments) of
  ("Text.characters", [StringValue text]) -> pure [foldr cons (Cloud []) (map (StringValue . pure) text)]
  ("Text.fromCharacters", [list]) -> do
    characters <- listValues list
    text <- mapM character characters
    pure [StringValue text]
  ("Data.source", [value]) -> do
    expression <- valueSource value
    pure [StringValue (Syntax.renderExpression expression)]
  ("Rec.run", [machine, entry, argument]) -> invoke machine entry argument
  ("Rec.runWith", [IntegerValue budget, machine, entry, argument]) -> do
    if budget < 0 then reject "negative evaluator budget" else do
      State.modify (\state -> state { localReductionQuotas = budget : localReductionQuotas state })
      answers <- invoke machine entry argument
      State.modify (\state -> state { localReductionQuotas = drop 1 (localReductionQuotas state) })
      pure answers
  _ -> pure [Operation operation arguments]

-- | Normalize a bounded literal beta fragment when constructing an already
-- parameterized rule. Keeping the ordered formal list and the rule category
-- unchanged is essential: an introduction moved across a callable boundary
-- would change scope, and changing a rule into a row could run its output early.
-- Unsupported applications retain their original syntax, rather than claiming
-- that their reduction is semantically forbidden.
constructRule :: Monad m => Environment -> Core.Expression -> Core.Expression
  -> Evaluation m [Value]
constructRule environment input output = do
  let formals = localNames input
  prepared <- if null formals then pure input else normalizeLiteralPattern input
  let retained = if binds prepared && localNames prepared == formals then prepared else input
  pure [Rule retained output environment]

-- | One finite construction traversal, with no evaluation of captured code.
-- Only pattern structure is descended; computation positions and quotations
-- remain opaque unless they are the exact immediate application admitted here.
-- Each visited eligibility/body node consumes the common reduction allowance.
-- Replacements are not revisited. Substitution reuses the immutable argument
-- tree, so repeated references neither replay work nor allocate fresh identity.
--
-- The argument and resulting body denote exactly one inert value, including
-- when that value is an empty cloud. Thus strict argument existence is already
-- established; this transformation cannot discard failure or nondeterminism.
normalizeLiteralPattern :: Monad m => Core.Expression -> Evaluation m Core.Expression
normalizeLiteralPattern expression = do
  tick
  case expression of
    Core.Apply (Core.Associate (Core.Introduce parameter) body) argument -> do
      inert <- inertLiteral argument
      if inert then do
        reduced <- literalBody parameter argument body
        pure (maybe expression id reduced)
      else pure expression
    Core.Choice members -> Core.Choice <$> mapM normalizeLiteralPattern members
    Core.Associate key result -> Core.Associate
      <$> normalizeLiteralPattern key <*> normalizeLiteralPattern result
    Core.Guard target condition ->
      (`Core.Guard` condition) <$> normalizeLiteralPattern target
    _ -> pure expression
  where
    inertLiteral :: Monad m => Core.Expression -> Evaluation m Bool
    inertLiteral target = do
      tick
      case target of
        Core.Number _ -> pure True
        Core.Text _ -> pure True
        Core.Choice members -> and <$> mapM inertLiteral members
        Core.Associate key result -> do
          keyInert <- inertLiteral key
          resultInert <- inertLiteral result
          pure (keyInert && resultInert)
        _ -> pure False

    literalBody :: Monad m => String -> Core.Expression -> Core.Expression
      -> Evaluation m (Maybe Core.Expression)
    literalBody parameter argument target = do
      tick
      case target of
        Core.Name [name] | name == parameter -> pure (Just argument)
        Core.Number _ -> pure (Just target)
        Core.Text _ -> pure (Just target)
        Core.Choice members -> fmap Core.Choice . sequence <$> mapM (literalBody parameter argument) members
        Core.Associate key result -> do
          preparedKey <- literalBody parameter argument key
          preparedResult <- literalBody parameter argument result
          pure (Core.Associate <$> preparedKey <*> preparedResult)
        _ -> pure Nothing

-- | Retain every whole-association guard inside its parameter scope. Peeling
-- only one guard would evaluate the outer condition of a left-associated chain
-- before its input parameters exist. This finite syntax walk preserves the guard
-- grouping on the output and does not execute any condition or allocation.
-- | Retain guard origin without copying condition syntax or captures. The
-- original lowering still owns the sole output tree; no condition executes
-- before the rule's input has introduced its local parameters.
constructGuardedRule :: Monad m => Environment -> Core.Expression -> Evaluation m [Value]
constructGuardedRule environment expression = case guardedAssociation expression of
  Just (input,output) | count > 0 -> do
    rules <- constructRule environment input output
    mapM (\rule -> checkedRuleGuard count rule >> pure (RuleGuard count rule)) rules
  _ -> rejectWith ImplementationError "invalid whole-association guard construction"
  where
    count = leadingGuards expression

leadingGuards :: Core.Expression -> Int
leadingGuards (Core.Guard target _) = 1 + leadingGuards target
leadingGuards _ = 0

checkedRuleGuard :: Monad m => Int -> Value
  -> Evaluation m (Core.Expression, Core.Expression, Environment)
checkedRuleGuard count value = case value of
  Rule input output captured | count > 0 && count <= leadingGuards output ->
    pure (input,output,captured)
  _ -> rejectWith ImplementationError "whole-association guard lost its Rule or guard prefix"

guardedAssociation :: Core.Expression -> Maybe (Core.Expression, Core.Expression)
guardedAssociation expression = case expression of
  Core.Associate input output -> Just (input, output)
  Core.Guard target condition -> do
    (input, output) <- guardedAssociation target
    pure (input, Core.Guard output condition)
  _ -> Nothing

binds :: Core.Expression -> Bool
binds expression = case expression of
  Core.Introduce _ -> True
  Core.Choice xs -> any binds xs
  Core.Apply f a -> binds f || binds a
  Core.Associate p r -> binds p || binds r
  Core.Guard v c -> binds v || binds c
  Core.Not x -> binds x
  Core.Select x -> binds x
  Core.Share _ x y -> binds x || binds y
  _ -> False

-- Temporary text marshalling observes indexed cons cells independently of row
-- order. Pattern matching below does not use this host representation adapter.
arrayFields :: Monad m => Value -> Evaluation m (Maybe [Value])
arrayFields (Cloud rows) | all isRow rows = do
  let indexed = [(key, result) | Row key result <- rows]
      keys = map fst indexed
      expected = map IntegerValue [0 .. toInteger (length indexed) - 1]
  if length (List.nub keys) /= length keys then reject "character-list observation requires single-valued indices"
    else pure (if all (\key -> elem key keys) expected then mapM (\key -> lookup key indexed) expected else Nothing)
  where
    isRow Row {} = True
    isRow _ = False
arrayFields (Cloud _) = rejectStop UnsupportedNormalization "non-table character-list observation remains unresolved"
arrayFields _ = pure Nothing

-- | Lists are ordinary indexed relations: {} or (head, tail). These helpers
-- marshal the temporary host string representation; they contain no lexical
-- classes, token recognition, grammar productions or application algorithms.
cons :: Value -> Value -> Value
cons headValue tailValue = Cloud [Row (IntegerValue 0) headValue, Row (IntegerValue 1) tailValue]

listValues :: Monad m => Value -> Evaluation m [Value]
listValues value = do
  tick
  fields <- arrayFields value
  case fields of
    Just [] -> pure []
    Just [h,t] -> (h:) <$> listValues t
    _ -> reject "expected a finite cons-list relation"

character :: Monad m => Value -> Evaluation m Char
character (StringValue [c]) = pure c
character _ = reject "expected a single-character text value"

-- Names emitted for logical binders must avoid nominal extraction references.
-- These names are source binders, whereas reserved roots denote existing values.
logicalScope :: Monad m => Value -> Evaluation m [String]
logicalScope value = do
  state <- State.get
  let reserved = reservedNames state
  if any (\identifier -> Set.member identifier (externalLogicalIdentifiers state)
        && Map.notMember identifier (externalLogicalReferences state)) (logicalIds value)
    then reject "Core reconstruction cannot name a captured logical variable in the selected source scope."
    else pure ()
  let reservedAll = Set.union reserved (Set.fromList (workBinderNames (Evaluated value)))
      allIds = List.nub (logicalIds value)
      ids = filter (`Map.notMember` externalLogicalReferences state) allIds
      candidates = [(if coreSelectionOnly state then "goal_" else "free") ++ show n | n <- [(0::Int)..]]
      names = take (length ids) (filter (`Set.notMember` reservedAll) candidates)
  State.modify' (\current -> current { logicalNames = Map.fromList (zip ids names) })
  pure names

bindLogicalScope :: [String] -> Syntax.Expression -> Syntax.Expression
bindLogicalScope names body = foldr (\name result ->
  Syntax.Apply (Syntax.Associate (Syntax.Introduce name) result) Syntax.Free) body names

valueSource :: Monad m => Value -> Evaluation m Syntax.Expression
valueSource original = do
  value <- materialize original
  names <- logicalScope value
  prepareSourceSharing (Evaluated value)
  body <- sourceIn names value >>= wrapSourceThunks
  pure (bindLogicalScope names body)

-- Reconstruction substitutes immutable captures and alpha-renames every local
-- binder away from its enclosing scope. It never resolves a capture using the
-- inspection caller's environment. Generated sharing is expanded only in this
-- pure fragment; unknown/runtime constructors remain explicit refusals.
-- | An exact signed owner already enforces the identical availability
-- restriction. Emitting that restriction as an additional outer guard first
-- would evaluate the owner under its own assumption and erase its producer on
-- rereading. Omit only this proved redundancy at the source boundary. Other
-- restrictions, member/capture owners and caller contexts remain untouched.
-- The one-slot indexed cloud is the existing solver's joint-equation encoding;
-- unwrapping it here proves the same single disequality, not a new inference.
sourceRequirementEnvelope :: Value -> Value
sourceRequirementEnvelope value = retainEnvelope value
  where
    facts = conditionEvidence value
    retainEnvelope (ProducedEvidence evidence body) = ProducedEvidence evidence (retainEnvelope body)
    retainEnvelope (OwnedGuard evidence body) = OwnedGuard evidence (retainEnvelope body)
    retainEnvelope (ContextualValue contexts body) = ContextualValue contexts (retainEnvelope body)
    retainEnvelope (Solved bindings body) = Solved bindings (retainEnvelope body)
    retainEnvelope (Restricted conditions body) = restrict
      (filter (not . redundant) conditions) (retainEnvelope body)
    retainEnvelope body = body
    redundant condition = let (left,right) = singleRestrictionOperands condition in any (same left right) facts
    singleRestrictionOperands (Cloud [Row (IntegerValue 0) left],Cloud [Row (IntegerValue 0) right]) = (left,right)
    singleRestrictionOperands condition = condition
    same left right (NegativeEquation a b) =
      (left == a && right == b) || (left == b && right == a)
    same _ _ _ = False

sourceIn :: Monad m => [String] -> Value -> Evaluation m Syntax.Expression
sourceIn occupied value = do
  tick
  case sourceRequirementEnvelope value of
    RuleGuard count result -> do
      (input,output,captured) <- checkedRuleGuard count result
      reserved <- reservedNames <$> State.get
      expression <- guardedRuleSource count (Set.toList reserved ++ occupied) captured Map.empty Map.empty input output
      pure (if capturedModuleAuthority input output captured then
        Syntax.Apply (Syntax.Module "Closure" [Syntax.Bind "closure" expression]) (Syntax.Text "closure")
        else expression)
    ProducedEvidence facts result -> do
      body <- sourceIn occupied result
      foldM (\target fact -> case fact of
        Existence operand -> Syntax.Guard target <$> sourceIn occupied operand
        _ -> do
          let (left,right) = equationEndpoints fact
          a <- sourceIn occupied left
          b <- sourceIn occupied right
          pure (case fact of
            PositiveEquation {} -> Syntax.Apply (Syntax.Associate a target) b
            NegativeEquation {} -> Syntax.Apply (Syntax.Associate (Syntax.Choice []) target)
              (Syntax.Not (Syntax.Apply (Syntax.Associate a (Syntax.Choice [])) b)))) body (reverse facts)
    OwnedGuard facts result -> do
      body <- sourceIn occupied result
      foldM (\target fact -> case fact of
        Existence operand -> Syntax.Guard target <$> sourceIn occupied operand
        _ -> do
          let (left,right) = equationEndpoints fact
          a <- sourceIn occupied left
          b <- sourceIn occupied right
          let comparison = Syntax.Apply (Syntax.Associate a (Syntax.Choice [])) b
          pure (Syntax.Guard target (case fact of
            PositiveEquation {} -> comparison
            NegativeEquation {} -> Syntax.Not comparison))) body (reverse facts)
    ContextualValue contexts result -> do
      body <- sourceIn occupied result
      retainedContextSource occupied contexts body
    Solved bindings result -> do
      body <- sourceIn occupied result
      tests <- mapM (\(identifier, target) -> do
        left <- sourceIn occupied (Logical identifier)
        right <- sourceIn occupied target
        pure (Syntax.Apply (Syntax.Associate left (Syntax.Choice [])) right)) bindings
      pure (Syntax.Guard body (Syntax.Not (Syntax.Select (Syntax.Choice (map Syntax.Not tests)))))
    Logical identifier -> do
      state <- State.get
      case Map.lookup identifier (externalLogicalReferences state) of
        Just reference -> pure reference
        Nothing -> maybe (rejectWith ImplementationError "logical variable escaped reconstruction scope")
          (pure . Syntax.Name . pure) (Map.lookup identifier (logicalNames state))
    Restricted conditions result -> do
      body <- sourceIn occupied result
      tests <- mapM (\(a,b) -> do
        left <- sourceIn occupied a
        right <- sourceIn occupied b
        pure (Syntax.Apply (Syntax.Associate left (Syntax.Choice [])) right)) conditions
      pure (Syntax.Guard body (Syntax.Not (Syntax.Select (Syntax.Choice tests))))
    Symbol identifier -> do
      names <- symbolNames <$> State.get
      maybe (reject "nominal source reconstruction requires its extraction-scope binding")
        (either reject pure . referenceSource) (Map.lookup identifier names)
    StringValue text -> pure (Syntax.Text text)
    IntegerValue number -> pure (Syntax.Number number)
    -- Use the same positive set proof as runtime consumers, rather than
    -- merging source strings which may conceal unsupported contextual worlds.
    Cloud members -> literalUnique members >>= fmap Syntax.Choice . mapM (sourceIn occupied)
    Row key result -> Syntax.Associate <$> sourceIn occupied key <*> sourceIn occupied result
    Operation _ _ -> do
      coreOnly <- coreSelectionOnly <$> State.get
      reject (if coreOnly then "Core reduction leaves specialist descriptions opaque; retain the original expression."
        else "use the source plan to reconstruct symbolic runtime operations")
    Sealed (Cloud members) -> Syntax.Module "Reconstructed" <$> mapM memberSource (groupMembers members)
    Sealed _ -> reject "invalid sealed interface"
    Rule input output captured -> do
      reserved <- reservedNames <$> State.get
      let pending = case output of
            Core.Name path -> Map.lookup (Source path) (pendingBindings captured)
            _ -> Nothing
      constant <- case (input,pending) of
        (Core.Introduce parameter,Just (BindingOccurrence origin _ target))
          | output /= Core.Name [parameter], null (envToList (contextEnvironment captured)) -> do
              thunk <- sourceThunk occupied origin (sourceWork occupied target)
              pure (case thunk of
                Just (Syntax.Apply reference (Syntax.Number 0)) -> Just reference
                _ -> Nothing)
        _ -> pure Nothing
      expression <- maybe (ruleSource (Set.toList reserved ++ occupied) captured Map.empty Map.empty input output) pure constant
      -- This carrier restores authority already captured by the closure. It
      -- does not wrap arbitrary root work: a root closure without ModuleScope
      -- remains unable to import. Selecting the one field returns the closure
      -- without import refresh or nominal construction.
      pure (if capturedModuleAuthority input output captured then
        Syntax.Apply (Syntax.Module "Closure"
          [Syntax.Bind "closure" expression]) (Syntax.Text "closure")
        else expression)
  where
    -- Body declarations collect all results for each explicit key. Group them
    -- before the first print so reconstruction is canonical immediately.
    groupMembers members =
      let names = List.nub [name | member <- members, Just name <- [memberName member]]
      in concat [[member | member <- members, memberName member == Just name] | name <- names]
        ++ [member | member <- members, memberName member == Nothing]
    memberName memberValue = case memberValue of
      Row (StringValue name) _ | sourceIdentifier name -> Just name
      ProducedEvidence _ result -> memberName result
      OwnedGuard _ result -> memberName result
      ContextualValue _ result -> memberName result
      Solved _ result -> memberName result
      Restricted _ result -> memberName result
      _ -> Nothing
    memberSource memberValue = case memberName memberValue of
      Just _ -> memberWrapped id memberValue
      Nothing -> Syntax.Spread . Syntax.Choice . pure <$> sourceIn occupied memberValue
    memberWrapped wrapper (Row (StringValue name) result) = Syntax.Bind name <$> sourceIn occupied (wrapper result)
    memberWrapped wrapper (ContextualValue contexts result) = memberWrapped (wrapper . ContextualValue contexts) result
    memberWrapped wrapper (Solved bindings result) = memberWrapped (wrapper . Solved bindings) result
    memberWrapped wrapper (Restricted conditions result) = memberWrapped (wrapper . Restricted conditions) result
    memberWrapped wrapper memberValue = Syntax.Spread . Syntax.Choice . pure <$> sourceIn occupied (wrapper memberValue)

ruleSource :: Monad m => [String] -> Environment -> Map.Map String String -> Map.Map Int Syntax.Expression -> Core.Expression -> Core.Expression -> Evaluation m Syntax.Expression
ruleSource occupied captured enclosing shared input output =
  guardedRuleSource 0 occupied captured enclosing shared input output

guardedRuleSource :: Monad m => Int -> [String] -> Environment -> Map.Map String String
  -> Map.Map Int Syntax.Expression -> Core.Expression -> Core.Expression -> Evaluation m Syntax.Expression
guardedRuleSource count occupied captured enclosing shared input output = do
  thunks <- sourceThunkDefinitions <$> State.get
  let locals = List.nub (localNames input)
      candidates = ["q" ++ show n | n <- [(0::Int)..]]
      -- Reader thunks are enclosing binders. A formal parameter must not shadow
      -- one already emitted; thunks emitted later receive these locals through
      -- the occupied set below, making hygiene independent of traversal order.
      names = take (length locals) (filter (`notElem`
        (map fst thunks ++ occupied ++ workBinderNames (Deferred output captured))) candidates)
      renaming = Map.union (Map.fromList (zip locals names)) enclosing
      used = occupied ++ names
  key <- coreSource used captured renaming shared True input
  let emit remaining expression
        | remaining == 0 = Syntax.Associate key <$> futureSource used captured renaming shared expression
        | Core.Guard target _ <- expression,
          Just (childInput,_) <- guardedAssociation target, binds childInput =
            Syntax.Associate key <$> futureSource used captured renaming shared expression
        | Core.Guard target condition <- expression = Syntax.Guard
            <$> emit (remaining - 1) target <*> futureSource used captured renaming shared condition
        | otherwise = rejectWith ImplementationError "whole-association source lost its guard prefix"
  emit count output

-- | Source for code which has not executed. Future allocation remains syntax;
-- allocated symbols are values and still use ordinary nominal reconstruction.
-- Lexical result-set sharing is represented by binding a cloud once, then
-- precipitating the cached cloud at each reference.
futureSource :: Monad m => [String] -> Environment -> Map.Map String String
  -> Map.Map Int Syntax.Expression -> Core.Expression -> Evaluation m Syntax.Expression
futureSource occupied captured renaming shared expression = do
  tick
  let recur = futureSource occupied captured renaming shared
  case expression of
    Core.Name (root:rest) | Just renamed <- Map.lookup root renaming ->
      pure (Syntax.Name (renamed:rest))
    Core.New -> pure Syntax.New
    Core.Collect headExpression conditions -> do
      checkCollectionHead headExpression
      reserved <- reservedNames <$> State.get
      let binders = List.nub (concatMap expressionLocalNames conditions)
          fresh = sourceNames (Set.toList reserved ++ Map.elems renaming ++ occupied) (length binders)
          scope = Map.union (Map.fromList (zip binders fresh)) renaming
          emit = futureSource (fresh ++ occupied) captured scope shared
      Syntax.Collect <$> emit headExpression <*> mapM emit conditions
    Core.Choice members -> Syntax.Choice <$> mapM recur members
    -- Keep extraction reader calls deferred, but do not inline the captured
    -- reader afresh on every reconstruction. Its exact inert body denotes the
    -- same logical identity; sourceIn chooses the existing extraction alias.
    Core.Apply function (Core.Choice [])
      | Just identifier <- capturedConstantReader captured renaming shared function ->
          sourceIn occupied (Logical identifier)
    Core.Apply function argument -> Syntax.Apply <$> recur function <*> recur argument
    Core.Associate input output -> ruleSource occupied captured renaming shared input output
    Core.Guard {} | Just (input,output) <- guardedAssociation expression, binds input ->
      guardedRuleSource (leadingGuards expression) occupied captured renaming shared input output
    Core.Guard target condition -> Syntax.Guard <$> recur target <*> recur condition
    Core.Not condition -> Syntax.Not <$> recur condition
    Core.Select operand -> Syntax.Select <$> recur operand
    Core.Share identifier computation body -> do
      source <- recur computation
      reserved <- reservedNames <$> State.get
      thunks <- sourceThunkDefinitions <$> State.get
      let binder = freshSourceName (map fst thunks ++ Set.toList reserved ++ occupied)
      target <- futureSource (binder:occupied) captured renaming
        (Map.insert identifier (Syntax.Select (Syntax.Name [binder])) shared) body
      pure (Syntax.Apply (Syntax.Associate (Syntax.Introduce binder) target) (Syntax.Choice [source]))
    -- An unprepared closed query must retain its surface sugar: lowering a
    -- complete product before query introductions are scoped can move binders
    -- into generated associations. No captures need substitution here.
    Core.Let [] body | captured == emptyEnvironment, Map.null renaming, Map.null shared ->
      pure (Syntax.Let [] body)
    Core.Let declarations body -> do
      (scope, emitted) <- foldM (\(scope, results) declaration -> do
        (next, result) <- futureDeclaration scope declaration
        pure (next, results ++ [result])) (renaming, []) declarations
      let bodyNames = queryIntroductionNames body
          bodyScope = foldr (\name -> Map.insert name name) scope bodyNames
      target <- futureSource (bodyNames ++ Map.elems scope ++ occupied) captured bodyScope shared (Core.lower body)
      pure (Syntax.Let emitted target)
    Core.Module name declarations -> do
      -- These declarations have not executed. Resolve enclosing captures while
      -- respecting sequential local shadowing; allocation stays future syntax.
      (_, emitted) <- foldM (\(scope, results) declaration -> do
        (next, result) <- futureDeclaration scope declaration
        pure (next, results ++ [result])) (renaming, []) declarations
      pure (Syntax.Module name emitted)
    Core.Import fresh target -> Syntax.Import fresh <$> recur target
    _ -> coreSource occupied captured renaming shared False expression


  where
    futureDeclaration scope declaration = case declaration of
      Syntax.Bind name value -> do
        source <- futureSource (Map.elems scope ++ occupied) captured scope shared (Core.lower value)
        pure (Map.insert name name scope, Syntax.Bind name source)
      Syntax.Namespace name children -> do
        (_, emitted) <- foldM (\(local, results) child -> do
          (next, result) <- futureDeclaration local child
          pure (next, results ++ [result])) (scope, []) children
        pure (Map.insert name name scope, Syntax.Namespace name emitted)
      Syntax.Spread value -> do
        source <- futureSource occupied captured scope shared (Core.lower value)
        pure (scope, Syntax.Spread source)
      Syntax.AnnotatedDeclaration annotations target -> do
        (next, source) <- futureDeclaration scope target
        pure (next, Syntax.AnnotatedDeclaration annotations source)


-- | Render meta-level work as ordinary source inside an existing logical scope.
-- This is used for pending lexical captures, not a new kind of language value.
-- Every recursive call visits a strict child or an earlier lexical snapshot.
sourceWork :: Monad m => [String] -> Work -> Evaluation m Syntax.Expression
sourceWork occupied work = do
  tick
  let recur = sourceWork occupied
  case work of
    BindingOccurrence origin _ target -> do
      thunk <- sourceThunk occupied origin (recur target)
      case thunk of
        Just reference -> pure reference
        Nothing -> do
          references <- sourceOccurrences <$> State.get
          maybe (recur target) pure (Map.lookup origin references)
    Evaluated value -> sourceIn occupied value
    StrictOperands operands target -> do
      body <- recur target
      arguments <- mapM recur (strictSourcePrerequisites operands target)
      strictSource occupied arguments body
    Application f x -> Syntax.Apply <$> recur f <*> recur x
    Alternatives xs -> Syntax.Select . Syntax.Choice <$> mapM recur xs
    ConstructCloud xs -> Syntax.Choice <$> mapM recur xs
    ConstructRow k v -> Syntax.Associate <$> recur k <*> recur v
    Precipitation x -> Syntax.Select <$> recur x
    Complement x -> Syntax.Not <$> recur x
    Guarded x c -> Syntax.Guard <$> recur x <*> recur c
    Scoped scope x -> do
      source <- recur x
      if null (logicalIds (scopeResult scope (Cloud []))) then pure source
        else Syntax.Guard source <$> sourceIn occupied (scopeResult scope (Cloud []))
    Deferred expression captured -> futureSource occupied captured Map.empty Map.empty expression
    ModuleExports boundary name keys captured -> do
      before <- sourceOccurrences <$> State.get
      declarations <- mapM (\key -> do
        source <- recur (bindingWork captured (Source [key]))
        registerSourceOccurrence captured key
        pure (Syntax.Bind key source)) keys
      spreads <- if envMember SpreadExports captured then do
        source <- recur (bindingWork captured SpreadExports)
        pure [Syntax.Spread source]
        else pure []
      State.modify' (\state -> state { sourceOccurrences = before })
      pure (exportSource boundary name (declarations ++ spreads))
    Shared bindings body captured -> do
      reserved <- reservedNames <$> State.get
      thunks <- sourceThunkDefinitions <$> State.get
      let names = sourceNames (map fst thunks ++ Set.toList reserved ++ occupied ++ workBinderNames work) (length bindings)
          shared = Map.fromList [(identifier,Syntax.Select (Syntax.Name [name]))
            | ((identifier,_),name) <- zip bindings names]
      sources <- mapM (sourceWork (names ++ occupied) . snd) bindings
      target <- futureSource (names ++ occupied) captured Map.empty shared body
      pure (foldr (\(name,source) result -> Syntax.Apply
        (Syntax.Associate (Syntax.Introduce name) result) (Syntax.Choice [source]))
        target (zip names sources))


-- Ordinary nonrecursive declarations retain pending work without demanding
-- that it has an output. Shared logical binders are allocated by the caller.
retainedContextSource :: Monad m => [String] -> [Work] -> Syntax.Expression
  -> Evaluation m Syntax.Expression
retainedContextSource occupied contexts body = do
  sources <- mapM (sourceWork occupied) contexts
  let operands = List.nub (concatMap (necessaryCallableOperands emptyEnvironment) contexts)
  observed <- mapM (sourceIn occupied) operands
  reserved <- reservedNames <$> State.get
  let names = sourceNames (Set.toList reserved ++ occupied) (length sources + length observed)
      (declarations,parameters) = splitAt (length sources) names
      dependent = foldr (\(name,operand) target -> Syntax.Apply
        (Syntax.Associate (Syntax.Introduce name) target) operand) body (zip parameters observed)
  pure (Syntax.Let [Syntax.Bind name source | (name,source) <- zip declarations sources] dependent)



registerSourceOccurrence :: Monad m => Environment -> String -> Evaluation m ()
registerSourceOccurrence captured key = case Map.lookup (Source [key]) (bindingOrigins captured) of
  Nothing -> pure ()
  Just origin -> State.modify' (\state -> state { sourceOccurrences =
    Map.insert origin (Syntax.Name [key]) (sourceOccurrences state) })

-- A finite occupied set can exclude only finitely many distinct candidates.
freshSourceName :: [String] -> String
freshSourceName occupied = choose 0
  where
    choose :: Integer -> String
    choose index = let candidate = "q" ++ show index
      in if candidate `elem` occupied then choose (index + 1) else candidate

sourceNames :: [String] -> Int -> [String]
sourceNames _ count | count <= 0 = []
sourceNames occupied count = let name = freshSourceName occupied
  in name : sourceNames (name:occupied) (count - 1)

-- | Select a known pending module export without demanding completion of the
-- entire interface. Unknown structure remains an ordinary saved application.
-- Each projection consumes one path component; descent through occurrence and
-- scope wrappers follows strict children of the finite saved-work graph.
sourceMemberWork :: Work -> String -> Work
sourceMemberWork work member = case work of
  BindingOccurrence _ _ target -> sourceMemberWork target member
  Scoped scope target -> Scoped scope (sourceMemberWork target member)
  ModuleExports _ _ keys captured -> moduleMemberWork keys captured (StringValue member)
  _ -> Application work (Evaluated (StringValue member))

coreSource :: Monad m => [String] -> Environment -> Map.Map String String -> Map.Map Int Syntax.Expression -> Bool -> Core.Expression -> Evaluation m Syntax.Expression
coreSource occupied captured renaming shared patternContext expression = do
  tick
  let recur = coreSource occupied captured renaming shared patternContext
      capturedSource values = case values of
        [value] -> case callableContext captured value of
          [] -> sourceIn occupied value
          contexts -> sourceIn occupied (ContextualValue contexts value)
        _ -> Syntax.Select . Syntax.Choice <$> mapM (sourceIn occupied) values
  case expression of
    Core.Name (root:rest) | Just renamed <- Map.lookup root renaming ->
      pure (Syntax.Name (renamed:rest))
    Core.Name name | Just work <- Map.lookup (Source name) (pendingBindings captured) -> sourceWork occupied (resolveWork captured work)
    Core.Name (root:members@(_:_))
      | Map.member (Source [root]) (pendingBindings captured) ->
          sourceWork occupied (foldl sourceMemberWork
            (resolveWork captured (bindingWork captured (Source [root]))) members)
    Core.Name name -> case envLookup (Source name) captured of
      Just values -> capturedSource values
      Nothing -> case name of
        root:_ | not (envMember (Source [root]) captured),
          Just _ <- builtinOperation name -> do
            -- Bootstrap operations are lexical references, not module fields.
            -- Refuse if the extraction scope would redirect that reference.
            reserved <- reservedNames <$> State.get
            if root `elem` occupied || Set.member root reserved
              then reject "builtin operation source reference is shadowed in the extraction scope"
              else pure (Syntax.Name name)
        _ -> qualifiedName captured name >>= capturedSource
    Core.Local identifier | Just work <- Map.lookup (Generated identifier) (pendingBindings captured) ->
      sourceWork occupied (resolveWork captured work)
    Core.Local identifier -> case Map.lookup identifier shared of
      Just source -> pure source
      Nothing -> maybe (rejectWith ImplementationError "missing captured generated reference") capturedSource
        (envLookup (Generated identifier) captured)
    Core.Introduce name -> case Map.lookup name renaming of
      Just renamed -> pure (Syntax.Introduce renamed)
      Nothing -> rejectWith ImplementationError "missing association binder during reconstruction"
    Core.Number number -> pure (Syntax.Number number)
    Core.Text text -> pure (Syntax.Text text)
    Core.New -> reject "cannot replay nominal allocation during reconstruction"
    Core.Free -> pure Syntax.Free
    Core.Collect headExpression conditions -> do
      checkCollectionHead headExpression
      reserved <- reservedNames <$> State.get
      let binders = List.nub (concatMap expressionLocalNames conditions)
          fresh = sourceNames (Set.toList reserved ++ Map.elems renaming ++ occupied) (length binders)
          scope = Map.union (Map.fromList (zip binders fresh)) renaming
          emit = futureSource (fresh ++ occupied) captured scope shared
      Syntax.Collect <$> emit headExpression <*> mapM emit conditions
    Core.Choice members -> Syntax.Choice <$> mapM recur members
    Core.Apply f x -> Syntax.Apply
      <$> coreSource occupied captured renaming shared False f <*> recur x
    Core.Associate input output
      | patternContext -> Syntax.Associate <$> recur input <*> recur output
      | otherwise -> ruleSource occupied captured renaming shared input output
    Core.Guard {} | not patternContext,
      Just (input,output) <- guardedAssociation expression, binds input ->
        guardedRuleSource (leadingGuards expression) occupied captured renaming shared input output
    Core.Guard target condition -> Syntax.Guard <$> recur target
      <*> futureSource occupied captured renaming shared condition
    Core.Not condition -> Syntax.Not <$> recur condition
    Core.Select operand -> Syntax.Select <$> recur operand
    Core.Share identifier computation body -> do
      source <- recur computation
      coreSource occupied captured renaming (Map.insert identifier source shared) patternContext body
    -- Preserve a nested module's lexical declarations by resolving it before
    -- emitting source. Parameter-dependent module bodies require the elaborator.
    Core.Let {} -> futureSource occupied captured renaming shared expression
    Core.Module _ _ -> evaluate captured expression >>= capturedSource
    Core.Import _ _ -> evaluate captured expression >>= capturedSource
    Core.Unsupported _ -> reject "unsupported expression during closure reconstruction"

-- | Generic relational request interpreter. Rec.call constructs data; only an
-- explicit Rec.run interprets it. Every transition/application consumes the
-- same finite reduction budget. Exhaustion refuses evaluation, never proves
-- failure. No grammar or input-specific decrease test is built into this engine.
invoke :: Monad m => Value -> Value -> Value -> Evaluation m [Value]
invoke machine entry argument = do
  tick
  targets <- apply machine entry
  requestsToRun <- fmap concat (mapM (\target -> apply target argument) targets)
  fmap (List.nub . concat) (mapM (drive machine) requestsToRun)

drive :: Monad m => Value -> Value -> Evaluation m [Value]
drive machine request = do
  tickFor Profile.RequestExecution
  case request of
    Operation "Rec.return" [value] -> pure [value]
    Operation "Rec.call" [entry, argument] -> invoke machine entry argument
    Operation "Rec.bind" [pending, continuation] -> do
      answers <- drive machine pending
      following <- fmap concat (mapM (apply continuation) answers)
      fmap (List.nub . concat) (mapM (drive machine) following)
    Operation "Rec.or" [Cloud alternatives] -> fmap (List.nub . concat) (mapM (drive machine) alternatives)
    _ -> reject "expected a symbolic recursive computation"

-- | Exact unordered relation-pattern matching. Each association consumes one
-- candidate member; all finite correspondences are explored. Binders in row
-- outputs extend the same scope as binders in keys. The recursion decreases the
-- remaining pattern/member count; the shared budget also bounds permutations.
-- A failed logical equation is still a demanded obligation. Keeping failed
-- attempts distinct from structurally inapplicable correspondences prevents a
-- later contradiction from resurrecting an earlier substitution. These finite
-- branch records remain internal to matching; callers receive ordinary scoped
-- requirement worlds and the successful environments separately.
data MatchAttempt = MatchAttempt Environment [Value] [LeafRequirement] Bool

-- | Each completed matching attempt owns its exact producer facts and its
-- own output contribution before alternative combination. The action executes
-- once; wrapping several support worlds never reruns it. Future/current source
-- frames remain the ordinary finite alternative frames.
inspectMatchedOutputs :: Monad m => [MatchAttempt]
  -> (Environment -> (Work, Evaluation m Inspection)) -> Evaluation m Inspection
inspectMatchedOutputs attempts contribution = do
  result <- inspectSourceAlternatives
    [let (fallback,action) = contribution scope
     in (fallback, action >>= retainProduced facts)
    | MatchAttempt scope _ facts True <- attempts]
  withCallWorlds (matchedRequirements attempts) result

matchedScopes :: [MatchAttempt] -> [Environment]
matchedScopes attempts = [scope | MatchAttempt scope _ _ True <- attempts]

matchedRequirements :: [MatchAttempt] -> [Value]
matchedRequirements [] = [Cloud []]
matchedRequirements attempts = List.nub (concat
  [worlds | MatchAttempt _ worlds _ complete <- attempts, not anyComplete || complete])
  where anyComplete = any (\(MatchAttempt _ _ _ complete) -> complete) attempts

match :: Monad m => Environment -> Core.Expression -> Value -> Evaluation m [Environment]
match environment patternExpression value = matchedScopes <$>
  matchAttempts (MatchAttempt environment [Cloud []] [] True) patternExpression value

matchAttempts :: Monad m => MatchAttempt -> Core.Expression -> Value -> Evaluation m [MatchAttempt]
matchAttempts attempt@(MatchAttempt _ _ _ False) _ _ = pure [attempt]
matchAttempts attempt@(MatchAttempt environment worlds facts True) patternExpression value = do
  tickFor Profile.Matching
  if contextual value then do
    scopes <- admit environment value
    concatMapM (\scope -> case patternExpression of
      Core.Introduce name
        | envMember (Source [name]) scope -> reject ("parameter would shadow an existing name: " ++ name)
        | otherwise -> pure [MatchAttempt (envInsert (Source [name]) [envelopeBare value] scope) worlds facts True]
      _ -> matchAttempts (MatchAttempt scope worlds facts True) patternExpression (bare value)) scopes
  else case patternExpression of
    Core.Introduce name
      | envMember (Source [name]) environment -> reject ("parameter would shadow an existing name: " ++ name)
      | otherwise -> pure [MatchAttempt (envInsert (Source [name]) [value] environment) worlds facts True]
    Core.Apply function inputPattern -> do
      relations <- evaluate environment function
      candidates <- fmap (List.nub . concat) (mapM (`preimages` value) relations)
      finishShape attempt value =<< concatMapM (matchAttempts attempt inputPattern) candidates
    Core.Share identifier computation body -> do
      values <- evaluate environment computation
      matchAttempts (MatchAttempt (envInsert (Generated identifier) values environment) worlds facts True) body value
    Core.Choice patterns -> case matchingView environment value of
      Cloud members -> do
        expanded <- fmap concat (mapM (expandPattern environment) patterns)
        finishShape attempt value =<< matchMemberAttempts attempt (List.nub expanded) (List.nub members)
      Logical _ -> rejectStop UnsupportedMatching "matching an unresolved cloud shape remains unresolved"
      _ -> finishShape attempt value []
    Core.Associate key result -> case matchingView environment value of
      Row actualKey actualResult -> do
        keys <- matchAttempts attempt key actualKey
        finishShape attempt value =<< concatMapM (\next -> matchAttempts next result actualResult) keys
      RuleGuard {} -> rejectStop UnsupportedMatching "matching symbolic association structure remains unresolved"
      Rule {} -> rejectStop UnsupportedMatching "matching symbolic association structure remains unresolved"
      Logical _ -> rejectStop UnsupportedMatching "matching an unresolved association shape remains unresolved"
      _ -> finishShape attempt value []
    Core.Guard target condition -> do
      (prepared,guardScope) <- preparePatternGuard environment condition
      targets <- matchAttempts (MatchAttempt guardScope worlds facts True) target value
      concatMapM (\next@(MatchAttempt scope requirements evidence complete) -> if not complete then pure [next] else do
        admitted <- evaluate scope prepared
        let identifiers = logicalIds (bare value) ++ expressionLogicalIds scope prepared
        if null admitted then pure (if null identifiers then [] else [MatchAttempt scope [] [] False])
        else do
          scopes <- concatMapM (admit scope) admitted
          mapM (\branch -> addMatchRequirement (matchingGuardRequirement identifiers branch)
            (MatchAttempt branch requirements evidence True)) scopes) targets
    _ -> do
      expected <- evaluate environment patternExpression
      concatMapM (unifyMatch attempt value) expected

-- | Resolve only the outer reference needed for dispatch. Row members and
-- captured references retain their identity for subsequent required matching.
-- Logical substitutions are acyclic by the occurs check.
matchingView :: Environment -> Value -> Value
matchingView scope value = case bare value of
  reference@(Logical identifier) -> case envLookup (LogicalBinding identifier) scope of
    Just (target:_) -> matchingView scope target
    _ -> reference
  target -> target

matchingEnvelope :: Environment -> Value -> Value
matchingEnvelope scope value = case envelopeBare value of
  ProducedEvidence facts target -> producedEvidence facts (matchingEnvelope scope target)
  OwnedGuard facts target -> ownedGuard facts (matchingEnvelope scope target)
  Logical identifier -> case envLookup (LogicalBinding identifier) scope of
    Just (target:_) -> matchingEnvelope scope target
    _ -> Logical identifier
  target -> target

matchingRequirement :: [Int] -> Environment -> Value
matchingRequirement identifiers scope =
  let assignments = [(identifier,resolve scope (Logical identifier))
        | identifier <- List.nub identifiers,
          resolve scope (Logical identifier) /= Logical identifier]
  in if null assignments then Cloud [] else Solved assignments (Cloud [])

matchingGuardRequirement :: [Int] -> Environment -> Value
matchingGuardRequirement identifiers scope = restrict
  [(left,right) | (left,right) <- contextRestrictions scope,
    any (`elem` identifiers) (logicalIds left ++ logicalIds right)]
  (matchingRequirement identifiers scope)

addMatchRequirement :: Monad m => Value -> MatchAttempt -> Evaluation m MatchAttempt
addMatchRequirement requirement (MatchAttempt scope worlds facts complete) = do
  joint <- withCallWorlds [requirement] (setCallWorlds worlds (CompleteInspection []))
  pure (MatchAttempt scope (callWorlds joint) facts complete)

-- Preserve the outer caller reference when a structural view was used. A
-- fixed structural mismatch contributes no requirement; a mismatch of a caller
-- logical variable refutes that variable's current world.
finishShape :: Monad m => MatchAttempt -> Value -> [MatchAttempt] -> Evaluation m [MatchAttempt]
finishShape (MatchAttempt scope _ _ _) value attempts = case bare value of
  Logical identifier -> if null attempts then pure [MatchAttempt scope [] [] False]
    else mapM (\attempt@(MatchAttempt next _ _ complete) -> if complete
      then addMatchRequirement (matchingRequirement [identifier] next) attempt
      else pure attempt) attempts
  _ -> pure attempts

unifyMatch :: Monad m => MatchAttempt -> Value -> Value -> Evaluation m [MatchAttempt]
unifyMatch (MatchAttempt scope worlds facts _) left right = do
  let identifiers = logicalIds (bare left) ++ logicalIds (bare right)
  scopes <- unify scope left right
  if null scopes then pure (if null identifiers then [] else [MatchAttempt scope [] [] False])
  else do
    isolated <- isolatedLeafMatchWorlds left right
    let produced = case isolated of
          Just _ | bare left /= bare right -> [PositiveEquation (bare left) (bare right)]
          _ -> []
    concatMapM (\next -> mapM (\requirement -> addMatchRequirement requirement
      (MatchAttempt next worlds (List.nub (facts ++ produced)) True))
      (case isolated of
        Just requirements -> requirements
        Nothing -> [matchingRequirement identifiers next])) scopes

-- | Successful leaf matching demands the original equation, independently of
-- the ambient assumptions which made this particular match applicable. For
-- example, matching @x@ with @y@ under local @x = 3, y = 3@ requires only
-- @x = y@; copying the solved ambient assignments would promote local guards.
-- Operand availability and the successful matching scopes remain with the
-- caller. Compound matches retain their existing requirement construction.
--
-- The isolated solver sees only two raw logical or inert leaves, so it cannot
-- import operand contexts, allocate, or inspect captures. It runs once per
-- successful match with the existing mandatory budget; leaf unification is
-- finite and its worlds remain alternatives rather than being conjoined.
isolatedLeafMatchWorlds :: Monad m => Value -> Value -> Evaluation m (Maybe [Value])
isolatedLeafMatchWorlds left right
  | leaf rawLeft && leaf rawRight = do
      scopes <- unify emptyEnvironment rawLeft rawRight
      pure (Just [scopeResult scope (Cloud []) | scope <- scopes])
  | otherwise = pure Nothing
  where
    rawLeft = bare left
    rawRight = bare right
    leaf :: Value -> Bool
    leaf Logical {} = True
    leaf IntegerValue {} = True
    leaf StringValue {} = True
    leaf Symbol {} = True
    leaf _ = False

-- | Guard-local introductions denote fresh logical parameters of the current
-- association, even though the guard is evaluated in expression position.
-- Prepare them before matching the guarded target, preserving references before
-- introduction and one shared identity across its resulting constraint worlds.
-- Nested callable associations and module bodies own separate binder scopes.
-- Nonbinding association data (including lowered tuple cells) remains traversable.
-- Each visit descends finite syntax and allocates at most once per introduction;
-- no nominal allocation or guard computation is executed during preparation.
preparePatternGuard :: Monad m => Environment -> Core.Expression
  -> Evaluation m (Core.Expression,Environment)
preparePatternGuard = visit
  where
    visit scope expression = do
      tick
      case expression of
        Core.Collect {} -> pure (expression,scope)
        Core.Introduce name
          | envMember (Source [name]) scope -> reject ("parameter would shadow an existing name: " ++ name)
          | otherwise -> do
              values <- evaluateBare scope Core.Free
              pure (Core.Name [name],envInsert (Source [name]) values scope)
        Core.Associate input _ | binds input -> pure (expression,scope)
        Core.Guard {} | Just (input,_) <- guardedAssociation expression, binds input -> pure (expression,scope)
        Core.Associate input output -> binary Core.Associate scope input output
        Core.Apply function argument -> binary Core.Apply scope function argument
        Core.Guard target condition -> binary Core.Guard scope target condition
        Core.Share identifier computation body -> binary (Core.Share identifier) scope computation body
        Core.Choice members -> do
          (reversed,next) <- foldM (\(results,current) member -> do
            (prepared,updated) <- visit current member
            pure (prepared:results,updated)) ([],scope) members
          pure (Core.Choice (reverse reversed),next)
        Core.Not condition -> unary Core.Not scope condition
        Core.Select operand -> unary Core.Select scope operand
        Core.Import fresh target -> unary (Core.Import fresh) scope target
        _ -> pure (expression,scope)
    unary constructor scope target = do
      (prepared,next) <- visit scope target
      pure (constructor prepared,next)
    binary constructor scope left right = do
      (first,next) <- visit scope left
      (second,final) <- visit next right
      pure (constructor first second,final)

-- Finite relational inversion explores all stored associations. Symbolic rules
-- reverse their output pattern, then retain their complete symbolic input domain.
-- Unsupported existential restrictions suspend; no arbitrary witness is selected.
-- Every recursive preimage and match consumes the common finite budget.
preimages :: Monad m => Value -> Value -> Evaluation m [Value]
preimages relation result = do
  tick
  scopes <- admit emptyEnvironment relation >>= concatMapM (`admit` result)
  fmap (List.nub . concat) $ mapM (\scope -> do
    candidates <- preimagesBare (resolve scope (bare relation)) (resolve scope (bare result))
    concatMapM (attach scope) candidates) scopes

-- Inverse matching has the same joint-context boundary as forward application.
-- In particular, an open association output constrains its caller variable;
-- literal comparison would lose that solution space before negation sees it.
preimagesBare :: Monad m => Value -> Value -> Evaluation m [Value]
preimagesBare relation result =
  case relation of
    RuleGuard count body -> checkedRuleGuard count body >> preimagesBare body result
    Row key output -> do
      scopes <- unify emptyEnvironment output result
      pure [scopeResult scope (resolve scope key) | scope <- scopes]
    Cloud members -> fmap (List.nub . concat) (mapM (`preimages` result) members)
    Sealed interface -> preimages interface result
    Rule input output captured -> do
      if containsLocalDeclarations output
        then rejectStop UnsupportedInverse "inverse matching through local declarations remains unresolved"
        else pure ()
      let names = localNames input
          reversed = referencesToParameters names output
      scopes <- match (activateRule input captured) reversed result
      fmap (List.nub . concat) (mapM (\scope ->
        completeInput input names scope) scopes)
    StringValue _ -> pure []
    IntegerValue _ -> pure []
    Symbol _ -> pure []
    Logical _ -> rejectStop UnsupportedInverse "inverse matching through an unresolved relation remains unresolved"
    _ -> reject "reverse solving requires a relation"
  where
    -- Formals absent from the output describe the entire remaining input
    -- domain, rather than one chosen witness. Allocate ordinary logical IDs
    -- only after output matching, so introductions in the reversed output keep
    -- their normal scope. This finite fold allocates at most once per formal;
    -- evaluation and unification retain their existing mandatory budgets.
    completeInput :: Monad m => Core.Expression -> [String] -> Environment -> Evaluation m [Value]
    completeInput input names scope = do
      (prepared,fresh) <- foldM (\(current,identifiers) name ->
        if envMember (Source [name]) current then pure (current,identifiers) else do
          values <- evaluate current Core.Free
          pure (envInsert (Source [name]) values current,
            identifiers ++ concatMap logicalIds values)) (scope,[]) (List.nub names)
      candidates <- map (scopeResult prepared) <$> evaluate prepared (parametersToReferences input)
      -- Negation may complement caller constraints, but not existential search
      -- constraints. Until those can be projected exactly, keep the original
      -- inverse suspended. Unrestricted fresh variables in returned data are
      -- the complete symbolic domain and require no existential restriction.
      if any (any (`elem` fresh) . contextIds) candidates
        then rejectStop UnsupportedInverse "inverse input constraints require existential projection"
        else pure candidates
    contextIds :: Value -> [Int]
    contextIds value = case value of
      ProducedEvidence facts target -> concatMap logicalIds (requirementValues facts) ++ contextIds target
      OwnedGuard facts target -> concatMap logicalIds (requirementValues facts) ++ contextIds target
      ContextualValue contexts target -> concatMap (concatMap logicalIds . workValues) contexts ++ contextIds target
      Solved bindings target -> concat [identifier:logicalIds bound | (identifier,bound) <- bindings]
        ++ contextIds target
      Restricted conditions target -> concat [logicalIds left ++ logicalIds right | (left,right) <- conditions]
        ++ contextIds target
      Row key target -> contextIds key ++ contextIds target
      Cloud members -> concatMap contextIds members
      Sealed target -> contextIds target
      _ -> []

-- | Inverse matching through local declarations still needs scope-aware
-- substitution beyond ordinary rule formals. Retain that original application
-- as reusable stopped work instead of reporting bad input.
containsLocalDeclarations :: Core.Expression -> Bool
containsLocalDeclarations expression = case expression of
  Core.Let {} -> True
  Core.Collect h cs -> any containsLocalDeclarations (h:cs)
  Core.Choice members -> any containsLocalDeclarations members
  Core.Apply function argument -> children function argument
  Core.Associate input output -> children input output
  Core.Guard target condition -> children target condition
  Core.Not target -> containsLocalDeclarations target
  Core.Select target -> containsLocalDeclarations target
  Core.Share _ computation body -> children computation body
  Core.Import _ target -> containsLocalDeclarations target
  Core.Module _ declarations -> any declarationContains declarations
  _ -> False
  where
    children left right = containsLocalDeclarations left || containsLocalDeclarations right
    declarationContains declaration = case declaration of
      Syntax.Bind _ value -> containsLocalDeclarations (Core.lower value)
      Syntax.Namespace _ declarations -> any declarationContains declarations
      Syntax.Spread value -> containsLocalDeclarations (Core.lower value)
      Syntax.AnnotatedDeclaration _ target -> declarationContains target

localNames :: Core.Expression -> [String]
localNames node = case node of
  Core.Introduce name -> [name]
  Core.Collect {} -> []
  Core.Choice xs -> concatMap localNames xs
  Core.Apply f x -> expressionLocalNames f ++ localNames x
  -- Association structure in an input pattern contributes local binders.
  Core.Associate input output -> localNames input ++ localNames output
  Core.Guard v c -> localNames v ++ expressionLocalNames c
  Core.Not x -> localNames x
  Core.Select x -> localNames x
  Core.Share _ x y -> localNames x ++ localNames y
  _ -> []

-- Guard computations introduce parameters into the enclosing association, while
-- callable values inside the computation establish their own lexical binders.
-- Lowered data associations still expose their expression-position parameters.
expressionLocalNames :: Core.Expression -> [String]
expressionLocalNames expression
  | callableExpression expression = []
  | otherwise = case expression of
      Core.Introduce name -> [name]
      Core.Collect {} -> []
      Core.Choice members -> concatMap expressionLocalNames members
      Core.Associate input output -> children input output
      Core.Apply function argument -> children function argument
      Core.Guard target condition -> children target condition
      Core.Share _ computation body -> children computation body
      Core.Not condition -> expressionLocalNames condition
      Core.Select operand -> expressionLocalNames operand
      Core.Import _ target -> expressionLocalNames target
      _ -> []
  where
    children left right = expressionLocalNames left ++ expressionLocalNames right

callableExpression :: Core.Expression -> Bool
callableExpression expression = case guardedAssociation expression of
  Just (input,_) -> binds input
  Nothing -> False

-- | Invocation shadows only lexical slots belonging to the activated pattern.
-- The immutable outer logical context and occurrence ownership remain intact.
activateRule :: Core.Expression -> Environment -> Environment
activateRule input captured = foldr (envDelete . Source . pure) captured (localNames input)

-- An ordered canonical traversal cannot cross expression-local callable scopes
-- without also tracking shadowing and the callable's own binder permutation.
-- Conservatively retain exhaustive outer permutation search in that case.
hasExpressionCallable :: Core.Expression -> Bool
hasExpressionCallable expression
  | callableExpression expression = True
  | otherwise = case expression of
      Core.Collect h cs -> any hasExpressionCallable (h:cs)
      Core.Choice members -> any hasExpressionCallable members
      Core.Associate input output -> children input output
      Core.Apply function argument -> children function argument
      Core.Guard target condition -> children target condition
      Core.Share _ computation body -> children computation body
      Core.Not condition -> hasExpressionCallable condition
      Core.Select operand -> hasExpressionCallable operand
      Core.Import _ target -> hasExpressionCallable target
      Core.Let {} -> True
      _ -> False
  where
    children left right = hasExpressionCallable left || hasExpressionCallable right

parametersToReferences :: Core.Expression -> Core.Expression
parametersToReferences = visit True
  where
    visit patternPosition expression
      | not patternPosition && callableExpression expression = expression
      | otherwise = case expression of
          Core.Introduce name -> Core.Name [name]
          Core.Choice members -> Core.Choice (map (visit patternPosition) members)
          Core.Associate input output -> Core.Associate (visit patternPosition input) (visit patternPosition output)
          Core.Apply function argument -> Core.Apply (visit False function) (visit patternPosition argument)
          Core.Guard target condition -> Core.Guard (visit patternPosition target) (visit False condition)
          Core.Not condition -> Core.Not (visit patternPosition condition)
          Core.Select operand -> Core.Select (visit patternPosition operand)
          Core.Share identifier computation body -> Core.Share identifier (visit False computation) (visit patternPosition body)
          _ -> expression

-- | Test free lexical dependence without traversing into local declarations as
-- if their names were enclosing parameters. This shares closure capture's
-- sequential-shadowing rule, including the local declaration body.
referencesParameters :: [String] -> Core.Expression -> Bool
referencesParameters names expression = not (null (envToList captures))
  where
    placeholders = envFromList [(Source [name], [Cloud []]) | name <- names]
    captures = usedCapture (Core.Choice []) expression placeholders

referencesToParameters :: [String] -> Core.Expression -> Core.Expression
referencesToParameters names expression = State.evalState (visit expression) names
  where
    visit :: Core.Expression -> State.State [String] Core.Expression
    visit node = do
      remaining <- State.get
      case node of
        Core.Name [name] | elem name remaining -> do
          State.put (filter (/= name) remaining)
          pure (Core.Introduce name)
        Core.Choice xs -> Core.Choice <$> mapM visit xs
        Core.Associate p r -> Core.Associate <$> visit p <*> visit r
        Core.Apply f x -> Core.Apply <$> visit f <*> visit x
        Core.Guard v c -> Core.Guard <$> visit v <*> visit c
        Core.Not x -> Core.Not <$> visit x
        Core.Select x -> Core.Select <$> visit x
        Core.Share i x y -> Core.Share i <$> visit x <*> visit y
        _ -> pure node

-- Reduce closed members before matching the set. A failed association contributes
-- no member, exactly as in construction; parameter-bearing members remain patterns.
-- Names unavailable until a preceding pattern binds them are deliberately deferred.
expandPattern :: Monad m => Environment -> Core.Expression -> Evaluation m [Core.Expression]
expandPattern scope patternExpression
  | binds patternExpression || not (available patternExpression) =
      if oneMember patternExpression then pure [patternExpression]
      else rejectStop UnsupportedMatching "relation-pattern membership depends on unresolved computation"
  | otherwise = do
      values <- evaluate scope patternExpression
      mapM (fmap Core.lower . valueSource) values
  where
    -- A computed row may disappear or multiply. Until the solver can determine
    -- that shape, counting its syntax as one member would prove false failures.
    oneMember node = case node of
      Core.Introduce _ -> True
      Core.Name _ -> True
      Core.Local identifier -> maybe False ((== 1) . length) (envLookup (Generated identifier) scope)
      Core.Number _ -> True
      Core.Text _ -> True
      Core.Choice _ -> True
      Core.Associate p r -> oneMember p && oneMember r
      _ -> False
    available node = case node of
      Core.Name name -> envMember (Source name) scope
      Core.Local identifier -> envMember (Generated identifier) scope
      Core.Choice xs -> all available xs
      Core.Associate p r -> available p && available r
      Core.Apply f x -> available f && available x
      Core.Guard v c -> available v && available c
      Core.Not x -> available x
      Core.Select x -> available x
      Core.Share _ _ _ -> False
      Core.Unsupported _ -> False
      _ -> True

matchMemberAttempts :: Monad m => MatchAttempt -> [Core.Expression] -> [Value] -> Evaluation m [MatchAttempt]
matchMemberAttempts attempt@(MatchAttempt _ _ _ False) _ _ = pure [attempt]
matchMemberAttempts (MatchAttempt scope worlds facts True) [] members = do
  scopes <- negateResults scope members
  mapM (\next -> addMatchRequirement (matchingGuardRequirement (concatMap logicalIds members) next)
    (MatchAttempt next worlds facts True)) scopes
matchMemberAttempts _ _ [] = pure []
matchMemberAttempts attempt (patternExpression:patterns) members = do
  tickFor Profile.Matching
  if not (any contextual members) && length patterns + 1 /= length members then pure [] else
    concatMapM (\(candidate, rest) -> do
      next <- matchAttempts attempt patternExpression candidate
      concatMapM (\branch -> matchMemberAttempts branch patterns rest) next) (picks members)
  where
    picks [] = []
    picks (x:xs) = (x,xs) : [(y,x:ys) | (y,ys) <- picks xs]

-- | Materialize only rules with a proved finite candidate domain. Candidate
-- sets may overapproximate the domain: ordinary application removes unsuccessful
-- keys. No witness is chosen for an unrestricted parameter. Traversal follows
-- finite syntax and captured, nonrecursive bindings. Syntax-only bound discovery
-- decreases the expression size; captured-domain exploration, transformations
-- and every candidate application consume the common reduction budget.
materialize :: Monad m => Value -> Evaluation m Value
materialize value = withoutProofDiagnostics $
  case value of
    ProducedEvidence facts result -> producedEvidence facts <$> materialize result
    OwnedGuard facts result -> ownedGuard facts <$> materialize result
    guarded@(RuleGuard count result) -> do
      _ <- checkedRuleGuard count result
      pure guarded
    rule@(Rule input output captured) -> do
      domain <- patternDomain captured input
      candidates <- case domain of
        Just keys -> pure (Just keys)
        Nothing -> case input of
          Core.Introduce name -> successDomain captured name output
          _ -> pure Nothing
      case candidates of
        Nothing -> pure rule
        Just keys | any (not . null . logicalIds) keys -> pure rule
        Just keys -> do
          tick
          stable <- (&&) <$> stableExpression captured input <*> stableExpression captured output
          if not stable then pure rule else do
            rows <- fmap concat $ mapM (\key -> do
              outputs <- apply rule key
              pure [Row key result | result <- outputs]) (List.nub keys)
            pure (Cloud (List.nub rows))
    -- Construction boundaries already normalized ordinary table members.
    -- Re-running set equality over deep immutable tables here is redundant;
    -- only newly encountered Rule members can change this cloud's members.
    Cloud members | not (any containsRule members) -> pure value
    Cloud originalMembers -> do
      members <- literalUnique originalMembers
      expanded <- mapM (\member -> case member of
        Rule {} -> do
          result <- materialize member
          pure (case result of Cloud rows -> (True, rows); _ -> (False, [result]))
        _ -> pure (False, [member])) members
      pure (if any fst expanded then Cloud (List.nub (concatMap snd expanded)) else Cloud members)
    Sealed interface -> Sealed <$> materialize interface
    ContextualValue contexts result -> ContextualValue contexts <$> materialize result
    Solved bindings result -> Solved bindings <$> materialize result
    Restricted conditions result -> Restricted conditions <$> materialize result
    _ -> pure value

-- Allocation cannot be replayed while converting a rule into a table: its
-- identity belongs to each actual call. Only structurally allocation-free
-- computations qualify for this optimization. Check referenced closures rather
-- than the whole capture environment, which may contain unrelated definitions.
stableExpression :: Monad m => Environment -> Core.Expression -> Evaluation m Bool
stableExpression captured expression = do
  tick
  let allStable = fmap and . mapM (stableExpression captured)
  case expression of
    Core.New -> pure False
    Core.Free -> pure False
    Core.Name name -> case envLookup (Source name) captured of
      Just values -> and <$> mapM stableValue values
      Nothing -> pure (length name == 1)
    Core.Local identifier -> maybe (pure False) (fmap and . mapM stableValue)
      (envLookup (Generated identifier) captured)
    Core.Apply f x -> allStable [f,x]
    Core.Associate p r -> allStable [p,r]
    Core.Collect h cs -> allStable (h:cs)
    Core.Choice xs -> allStable xs
    Core.Guard v c -> allStable [v,c]
    Core.Not x -> allStable [x]
    Core.Select x -> allStable [x]
    Core.Share _ x y -> allStable [x,y]
    Core.Let {} -> pure False
    Core.Module _ _ -> pure False
    Core.Import _ _ -> pure False
    Core.Unsupported _ -> pure False
    _ -> pure True
  where
    stableValue (Rule input output environment) =
      (&&) <$> stableExpression environment input <*> stableExpression environment output
    stableValue (Cloud members) = and <$> mapM stableValue members
    stableValue (Row key result) = (&&) <$> stableValue key <*> stableValue result
    stableValue (Sealed interface) = stableValue interface
    stableValue (ContextualValue _ _) = pure False
    stableValue (Solved _ _) = pure False
    stableValue (Restricted _ _) = pure False
    stableValue (Operation _ arguments) = and <$> mapM stableValue arguments
    stableValue (Logical _) = pure False
    stableValue _ = pure True

-- A syntactically closed reference is safe to inspect without replaying fresh
-- allocation or speculative evaluation. Other computations remain symbolic.
knownRelation :: Environment -> Core.Expression -> Maybe Value
knownRelation environment expression = case expression of
  Core.Name name -> case envLookup (Source name) environment of
    Just [value] -> Just value
    _ -> Nothing
  Core.Local identifier -> case envLookup (Generated identifier) environment of
    Just [value] -> Just value
    _ -> Nothing
  _ -> Nothing

closedDomain :: Monad m => Value -> Evaluation m (Maybe [Value])
closedDomain value = do
  tick
  case value of
    Row key _ | null (logicalIds key) -> pure (Just [key])
    Cloud members -> fmap (fmap (List.nub . concat) . sequence) (mapM closedDomain members)
    Sealed interface -> closedDomain interface
    Rule {} -> do
      reduced <- materialize value
      case reduced of
        Rule {} -> pure Nothing
        _ -> closedDomain reduced
    StringValue _ -> pure (Just [])
    IntegerValue _ -> pure (Just [])
    Symbol _ -> pure (Just [])
    _ -> pure Nothing

patternDomain :: Monad m => Environment -> Core.Expression -> Evaluation m (Maybe [Value])
patternDomain captured input = withoutProofDiagnostics $
  case input of
    Core.Apply function _ | Just relation <- knownRelation captured function -> do
      domain <- closedDomain relation
      case domain of
        Nothing -> pure Nothing
        Just keys -> do
          stable <- stableExpression captured function
          if stable then Just . List.nub . concat <$> mapM (apply relation) keys
            else pure Nothing
    _ -> pure Nothing

-- Bound the successful inputs of an expression with respect to one parameter.
-- A choice needs a bound for every branch. A guard needs a bound from either
-- its result or its positive condition; negation alone never bounds a domain.
-- For nested application, success requires the argument computation to succeed.
successDomain :: Monad m => Environment -> String -> Core.Expression -> Evaluation m (Maybe [Value])
successDomain captured name expression =
  case expression of
    Core.Apply function (Core.Name [parameter])
      | parameter == name, Just relation <- knownRelation captured function -> closedDomain relation
    Core.Apply function argument -> do
      bound <- successDomain captured name argument
      case bound of
        Just _ -> pure bound
        Nothing -> case (knownRelation captured function, argument) of
          (Just downstream, Core.Apply inner (Core.Name [parameter]))
            | parameter == name, Just upstream <- knownRelation captured inner -> do
                domain <- closedDomain downstream
                case domain of
                  Just keys -> finitePreimages upstream keys
                  Nothing -> pure Nothing
          _ -> pure Nothing
    Core.Select (Core.Choice members) -> fmap (fmap (List.nub . concat) . sequence)
      (mapM (successDomain captured name) members)
    Core.Select operand -> successDomain captured name operand
    -- A cloud itself succeeds even when every member expression fails.
    Core.Choice _ -> pure Nothing
    Core.Guard target condition -> do
      resultBound <- successDomain captured name target
      case resultBound of
        Just _ -> pure resultBound
        Nothing -> successDomain captured name condition
    _ -> pure Nothing

-- | Finite structural inverse discovery. Templates are inspected, never run:
-- in particular allocation-bearing closures cannot be speculatively invoked.
-- Every formal must be determined in every solution. An unresolved remainder
-- invalidates the bound rather than being replaced by one satisfying witness.
-- Recursion traverses finite syntax and finite set matchings; normal evaluator
-- ticks also bound this optional proof's potentially exponential search.
finitePreimages :: Monad m => Value -> [Value] -> Evaluation m (Maybe [Value])
finitePreimages relation keys = do
  tick
  case relation of
    RuleGuard count body -> checkedRuleGuard count body >> finitePreimages body keys
    Sealed interface -> finitePreimages interface keys
    Cloud members -> fmap (fmap (List.nub . concat) . sequence)
      (mapM (`finitePreimages` keys) members)
    Row key _ | null (logicalIds key) -> pure (Just [key])
    Rule input output captured -> do
      stable <- (&&) <$> stableExpression captured input <*> stableExpression captured output
      if not stable then pure Nothing else do
        let names = List.nub (localNames input)
            parameters = Map.fromList (zip names [0..])
            template = structuralTemplate captured parameters Map.empty
            alternatives (Core.Guard target _) = alternatives target
            alternatives (Core.Select (Core.Choice branches)) = concat <$> mapM alternatives branches
            alternatives expression = (:[]) <$> template expression
        case (template input, if null (localNames output) then alternatives output else Nothing) of
          (Just domain, Just images) -> do
            matches <- mapM (\image -> mapM (structuralMatches emptyEnvironment image) keys) images
            pure $ do
              scopes <- concat . concat <$> mapM sequence matches
              let candidates = map (`resolve` domain) scopes
              if any (not . null . logicalIds) candidates then Nothing
                else Just (List.nub candidates)
          _ -> pure Nothing
    StringValue _ -> pure (Just [])
    IntegerValue _ -> pure (Just [])
    Symbol _ -> pure (Just [])
    _ -> pure Nothing

-- Templates admit only total structural constructors and closed captures.
-- Nested guards are excluded: a failed cloud member changes its shape. Only
-- the outer output filter is omitted by finitePreimages, where doing so safely
-- overapproximates the successful input domain. Nested binders remain opaque.
structuralTemplate :: Environment -> Map.Map String Int -> Map.Map Int Value -> Core.Expression -> Maybe Value
structuralTemplate captured parameters shared expression =
  let recurse = structuralTemplate captured parameters shared
      closed value | null (logicalIds value) = Just value
                   | otherwise = Nothing
  in case expression of
    Core.Introduce name -> Logical <$> Map.lookup name parameters
    Core.Name [name] | Just identifier <- Map.lookup name parameters -> Just (Logical identifier)
    Core.Name name -> case envLookup (Source name) captured of
      Just [value] -> closed value
      _ -> Nothing
    Core.Local identifier -> case Map.lookup identifier shared of
      Just value -> Just value
      Nothing -> case envLookup (Generated identifier) captured of
        Just [value] -> closed value
        _ -> Nothing
    Core.Number number -> Just (IntegerValue number)
    Core.Text text -> Just (StringValue text)
    Core.Choice members -> Cloud <$> mapM recurse members
    Core.Associate input output -> Row <$> recurse input <*> recurse output
    Core.Share identifier computation body -> do
      value <- recurse computation
      structuralTemplate captured parameters (Map.insert identifier value shared) body
    _ -> Nothing

-- | Set matching uses inclusion in both directions, allowing duplicate collapse.
-- Nothing denotes an unsupported comparison, never a proved mismatch. Private
-- substitutions cannot escape: finitePreimages returns only closed inputs.
structuralMatches :: Monad m => Environment -> Value -> Value -> Evaluation m (Maybe [Environment])
structuralMatches scope left right = do
  tick
  let a = resolve scope left
      b = resolve scope right
      bind identifier value
        | identifier `elem` logicalIds value = pure (Just [])
        | otherwise = pure (Just [envInsert (LogicalBinding identifier) [value] scope])
      continue result action = case result of
        Nothing -> pure Nothing
        Just scopes -> fmap (fmap concat . sequence) (mapM action scopes)
      subset environment [] _ = pure (Just [environment])
      subset environment (member:rest) candidates = do
        matched <- fmap (fmap concat . sequence) (mapM (structuralMatches environment member) candidates)
        continue matched (\next -> subset next rest candidates)
  if a == b then pure (Just [scope]) else case (a,b) of
    (Logical identifier, value) -> bind identifier value
    (value, Logical identifier) -> bind identifier value
    (Sealed interface, value) -> structuralMatches scope interface value
    (value, Sealed interface) -> structuralMatches scope value interface
    (Row key result, Row otherKey otherResult) -> do
      matched <- structuralMatches scope key otherKey
      continue matched (\next -> structuralMatches next result otherResult)
    (Cloud members, Cloud others) -> do
      matched <- subset scope members others
      continue matched (\next -> subset next others members)
    (RuleGuard {}, _) -> pure Nothing
    (_, RuleGuard {}) -> pure Nothing
    (Rule {}, _) -> pure Nothing
    (_, Rule {}) -> pure Nothing
    (ContextualValue {}, _) -> pure Nothing
    (_, ContextualValue {}) -> pure Nothing
    (Solved {}, _) -> pure Nothing
    (_, Solved {}) -> pure Nothing
    (Restricted {}, _) -> pure Nothing
    (_, Restricted {}) -> pure Nothing
    (Operation {}, _) -> pure Nothing
    (_, Operation {}) -> pure Nothing
    _ -> pure (Just [])

-- | Literal comparison uses constructed structure, never executes a relation.
-- The machinery Eq instance remains separate: caches need exact stored identity.
-- Binder permutations are finite; choosing the least tree also canonicalizes
-- unordered clouds whose first variable occurrence has no intrinsic order.
data LiteralTree = LiteralTree String [LiteralTree] deriving (Eq, Ord)

type LiteralNames = Map.Map String LiteralTree
type LiteralLocals = Map.Map Int LiteralTree

literalNode :: String -> [LiteralTree] -> LiteralTree
literalNode = LiteralTree

literalSet :: String -> [LiteralTree] -> LiteralTree
literalSet tag = LiteralTree tag . List.sort . List.nub

literalValue :: Monad m => Value -> Evaluation m (Maybe LiteralTree)
literalValue = literalValueIn False

-- Rigid context tokens are used only to prove duplicate alternatives, never
-- to refute equality or unify caller variables by their allocation identity.
literalValueIn :: Monad m => Bool -> Value -> Evaluation m (Maybe LiteralTree)
literalValueIn rigid = literalValueAt rigid 0

-- Captured constructed values occupy the same lexical depth as inline syntax.
-- Their internal binders are rebased without changing any enclosing references.
-- A syntactic empty cloud succeeds without matching, allocation or scope.
-- Removing only this guard proves a small equality without treating arbitrary
-- condition representations as equivalent.
neutralPrefix :: Int -> Core.Expression -> Maybe Core.Expression
neutralPrefix 0 expression = Just expression
neutralPrefix count (Core.Guard target (Core.Choice []))
  | count > 0 = neutralPrefix (count - 1) target
neutralPrefix _ _ = Nothing

literalValueAt :: Monad m => Bool -> Int -> Value -> Evaluation m (Maybe LiteralTree)
literalValueAt rigid depth value = do
  tick
  if plainData value then pure (plainLiteralTree value) else case value of
    RuleGuard count result -> do
      (input,output,captured) <- checkedRuleGuard count result
      case neutralPrefix count output of
        Just target | not rigid -> literalRule rigid captured Map.empty Map.empty depth input target
        _ -> do
          body <- literalValueAt rigid depth result
          pure (fmap (\tree -> literalNode ("whole-rule-guards:" ++ show count) [tree]) body)
    ProducedEvidence facts result | rigid -> evidenceTree "produced-evidence" facts result
    OwnedGuard facts result | rigid -> evidenceTree "owned-guard" facts result
    Logical identifier | rigid -> pure (Just (literalNode ("logical:" ++ show identifier) []))
    Solved assignments result | rigid -> do
      bindings <- mapM (\(identifier,target) -> fmap (fmap (\tree -> literalNode ("binding:" ++ show identifier) [tree])) (literalValueAt rigid depth target)) assignments
      body <- literalValueAt rigid depth result
      pure (literalNode "solved" <$> sequence [literalSet "bindings" <$> sequence bindings, body])
    Restricted conditions result | rigid -> do
      restrictions <- mapM (\(left,right) -> do
        a <- literalValueAt rigid depth left
        b <- literalValueAt rigid depth right
        pure (literalNode "restriction" <$> sequence [a,b])) conditions
      body <- literalValueAt rigid depth result
      pure (literalNode "restricted" <$> sequence [literalSet "conditions" <$> sequence restrictions, body])
    Symbol identifier -> pure (Just (literalNode ("symbol:" ++ show identifier) []))
    StringValue text -> pure (Just (literalNode ("text:" ++ show text) []))
    IntegerValue number -> pure (Just (literalNode ("number:" ++ show number) []))
    Row key result -> binary "association" key result
    Cloud members -> fmap (fmap (literalSet "cloud") . sequence) (mapM (literalValueAt rigid depth) members)
    Rule input output captured -> literalRule rigid captured Map.empty Map.empty depth input output
    Operation name arguments -> fmap (fmap (literalNode ("operation:" ++ name)) . sequence)
      (mapM (literalValueAt rigid depth) arguments)
    Sealed interface -> literalValueAt rigid depth interface
    _ -> pure Nothing
  where
    evidenceTree tag facts result = do
      equations <- mapM (\fact -> do
        let (left,right) = equationEndpoints fact
        a <- literalValueAt rigid depth left
        b <- literalValueAt rigid depth right
        let sign = case fact of
              Existence {} -> "existence"
              PositiveEquation {} -> "positive-equation"
              NegativeEquation {} -> "negative-equation"
        pure (literalNode sign <$> sequence [a,b])) facts
      body <- literalValueAt rigid depth result
      pure (literalNode tag <$> sequence [literalSet "equations" <$> sequence equations,body])
    binary tag left right = do
      a <- literalValueAt rigid depth left
      b <- literalValueAt rigid depth right
      pure (literalNode tag <$> sequence [a,b])

-- | An ordered input fixes the least binder permutation before the output is
-- compared. At each first variable occurrence, the least remaining rendered
-- bound token must win. Token indices sort lexically (10 precedes 2), matching
-- LiteralTree exactly. References count as occurrences even before introduction.
-- Unique literal-key clouds have a fixed member order independent of binders;
-- all other unordered clouds and generated/shared scopes retain exhaustive
-- permutation search. Traversal consumes finite syntax and never evaluates it.
orderedLiteralAssignment :: [String] -> Core.Expression -> Maybe [Int]
orderedLiteralAssignment parameters input = do
  order <- List.nub <$> visit input
  if length order /= length parameters then Nothing else do
    let indices = List.sortOn show [0 .. length parameters - 1]
        assignments = Map.fromList (zip order indices)
    mapM (`Map.lookup` assignments) parameters
  where
    together left right = (++) <$> visit left <*> visit right
    visit expression = case expression of
      Core.Introduce name -> Just [name | name `elem` parameters]
      Core.Name (name:_) -> Just [name | name `elem` parameters]
      Core.Name [] -> Just []
      Core.Number _ -> Just []
      Core.Text _ -> Just []
      Core.New -> Just []
      Core.Free -> Just []
      Core.Associate key result -> together key result
      Core.Apply function argument -> together function argument
      Core.Guard target condition
        | hasExpressionCallable condition -> Nothing
        | otherwise -> together target condition
      Core.Not condition -> visit condition
      Core.Select target -> visit target
      Core.Choice [] -> Just []
      Core.Choice [member] -> visit member
      Core.Choice members -> do
        rows <- literalKeyedRows members
        concat <$> mapM (visit . snd) rows
      _ -> Nothing

-- Literal keys fix correspondence independently of parameter renaming.
literalKeyedRows :: [Core.Expression] -> Maybe [(LiteralTree,Core.Expression)]
literalKeyedRows members = do
  rows <- mapM literalRow members
  let keys = map fst rows
  if length (List.nub keys) /= length keys then Nothing
    else Just (List.sortOn fst rows)
  where
    literalRow (Core.Associate (Core.Number key) result) =
      Just (literalNode ("number:" ++ show key) [],result)
    literalRow (Core.Associate (Core.Text key) result) =
      Just (literalNode ("text:" ++ show key) [],result)
    literalRow _ = Nothing

literalRule :: Monad m => Bool -> Environment -> LiteralNames -> LiteralLocals -> Int
  -> Core.Expression -> Core.Expression -> Evaluation m (Maybe LiteralTree)
literalRule rigid captured outer locals depth input output = do
  let names = List.nub (localNames input)
      assignments = maybe (List.permutations [0 .. length names - 1]) pure
        (orderedLiteralAssignment names input)
  alternatives <- mapM (\indices -> do
    tick
    let parameters = Map.union (Map.fromList
          [(name, literalNode ("bound:" ++ show depth ++ ":" ++ show index) [])
          | (name,index) <- zip names indices]) outer
    a <- literalExpression rigid captured parameters locals (depth + 1) True input
    b <- literalExpression rigid captured parameters locals (depth + 1) False output
    pure (literalNode "association" <$> sequence [a,b])) assignments
  context <- if rigid then do
    let initial = List.nub (concatMap logicalIds (environmentValues (usedCapture input output captured)))
        -- Conjunctive disequalities can be projected separately. Alternative
        -- refinement worlds remain whole records, preserving their correlation.
        records = [(LogicalBinding identifier,[value],identifier:logicalIds value)
          | (LogicalBinding identifier,values) <- envToList captured, value <- values]
          ++ [(Conditions,[Restricted [condition] (Cloud [])],logicalIds left ++ logicalIds right)
             | condition@(left,right) <- contextRestrictions captured]
          ++ [(Refinement identifiers,values,identifiers ++ concatMap logicalIds values)
             | (identifiers,values) <- refinementEntries captured]
          ++ [(Required,values,concatMap logicalIds values)
             | let values = envFind [] Required captured, not (null values)]
        connected identifiers =
          let more = List.nub (identifiers ++ concat
                [edge | (_,_,edge) <- records, any (`elem` identifiers) edge])
          in if more == identifiers then identifiers else connected more
        support = connected initial
        relevant = [(key,values) | (key,values,edge) <- records, any (`elem` support) edge]
    trees <- mapM (\(key,values) -> fmap (fmap (literalSet ("context:" ++ show key)) . sequence)
      (mapM (literalValueIn True) values)) relevant
    pure (literalSet "context" <$> sequence trees)
    else pure (Just (literalSet "context" []))
  let authority tree = if capturedModuleAuthority input output captured
        then literalNode "moduleAuthority" [tree] else tree
  pure $ if not (Map.null (pendingBindings (usedCapture input output captured))) then Nothing
    else case (sequence alternatives, context) of
      (Just trees@(_:_), Just (LiteralTree _ [])) -> Just (authority (minimum trees))
      (Just trees@(_:_), Just records) -> Just (literalNode "contextualClosure" [authority (minimum trees),records])
      _ -> Nothing

-- Captured names are substituted as already constructed values. No environment
-- traversal is performed beyond references actually present in the expression.
-- Unsupported contextual captures retain the ordinary symbolic refusal boundary.
literalExpression :: Monad m => Bool -> Environment -> LiteralNames -> LiteralLocals -> Int -> Bool
  -> Core.Expression -> Evaluation m (Maybe LiteralTree)
literalExpression rigid captured names locals depth patternPosition expression = do
  tick
  let recurse = literalExpression rigid captured names locals depth patternPosition
      unary tag operand = fmap (fmap (literalNode tag . (:[]))) (recurse operand)
      binary tag left right = do
        a <- recurse left
        b <- recurse right
        pure (literalNode tag <$> sequence [a,b])
      values xs = fmap (fmap (\trees -> literalNode "select" [literalSet "cloud" trees]) . sequence) (mapM (literalValueAt rigid depth . resolve captured) xs)
      reference path
        | Map.member (Source path) (pendingBindings captured)
          || (case path of root:_ -> Map.member (Source [root]) (pendingBindings captured); _ -> False) = pure Nothing
        | otherwise = case envLookup (Source path) captured of
          Just [value] -> literalValueAt rigid depth (resolve captured value)
          Just xs -> values xs
          Nothing -> case path of
            root:members@(_:_) -> case envLookup (Source [root]) captured of
              Just roots -> case foldM literalMembers roots members of
                Just [value] -> literalValueAt rigid depth (resolve captured value)
                Just xs -> values xs
                Nothing -> pure Nothing
              _ -> maybe (pure Nothing) (literalValueAt rigid depth) (builtinOperation path)
            _ -> maybe (pure Nothing) (literalValueAt rigid depth) (builtinOperation path)
  case expression of
    Core.Name (name:members) | Just parameter <- Map.lookup name names ->
      pure (Just (if null members then parameter else literalNode ("path:" ++ show members) [parameter]))
    Core.Name path -> reference path
    Core.Introduce name -> pure (Map.lookup name names)
    Core.Local identifier -> case Map.lookup identifier locals of
      Just local -> pure (Just local)
      Nothing -> case envLookup (Generated identifier) captured of
        Just [value] -> literalValueAt rigid depth (resolve captured value)
        Just xs -> values xs
        Nothing -> pure Nothing
    Core.Number number -> literalValueAt rigid depth (IntegerValue number)
    Core.Text text -> literalValueAt rigid depth (StringValue text)
    Core.New -> pure (Just (literalNode "new" []))
    Core.Free -> pure (Just (literalNode "free" []))
    Core.Collect h cs -> do
      let binders = List.nub (concatMap expressionLocalNames cs)
          scoped = foldr (\(name,index) -> Map.insert name (literalNode ("collect-bound:" ++ show depth ++ ":" ++ show index) [])) names (zip binders [0 :: Int ..])
          visit = literalExpression rigid captured scoped locals (depth + 1) False
      pieces <- mapM visit (h:cs)
      pure (literalNode "collect" <$> sequence pieces)
    Core.Choice members -> fmap (fmap (literalSet "cloud") . sequence) (mapM recurse members)
    Core.Associate input output
      | patternPosition || null (localNames input) -> binary "association" input output
      | otherwise -> literalRule rigid captured names locals depth input output
    Core.Apply function _ | patternPosition, not (null (localNames function)) -> pure Nothing
    Core.Apply function argument -> binary "apply" function argument
    Core.Guard target (Core.Choice []) | not rigid, not patternPosition -> recurse target
    Core.Guard {} | not patternPosition,
      Just (input,output) <- guardedAssociation expression, binds input ->
        literalRule rigid captured names locals depth input output
    Core.Guard target condition -> do
      targetTree <- recurse target
      conditionTree <- literalExpression rigid captured names locals depth False condition
      pure (literalNode "guard" <$> sequence [targetTree,conditionTree])
    Core.Not operand -> unary "not" operand
    Core.Select operand -> unary "select" operand
    Core.Let declarations body ->
      literalLexicalDeclarations rigid captured names locals (depth + 1) declarations body
    Core.Module _ declarations -> do
      body <- literalDeclarations rigid captured names locals (depth + 1) declarations
      pure (literalNode "module" <$> body)
    Core.Import fresh target -> unary ("import:" ++ show fresh) target
    Core.Share identifier computation body | patternPosition -> do
      computationTree <- recurse computation
      case computationTree of
        Nothing -> pure Nothing
        Just tree -> literalExpression rigid captured names (Map.insert identifier tree locals) depth True body
    Core.Share identifier computation body -> do
      computationTree <- recurse computation
      let parameter = literalNode ("bound:" ++ show depth ++ ":0") []
          local = literalNode "select" [parameter]
      bodyTree <- literalExpression rigid captured names (Map.insert identifier local locals) (depth + 1) patternPosition body
      pure $ do
        computationValue <- computationTree
        target <- bodyTree
        Just (literalNode "apply" [literalNode "association" [parameter,target],
          literalSet "cloud" [computationValue]])
    _ -> pure Nothing

-- | Local declarations have private lexical names. Canonical slots preserve
-- sequential shadowing, repeated-binding accumulation and qualified references;
-- namespace member spellings remain public through literalDeclarations. Every
-- step consumes a declaration or descends finite expression syntax. Body-local
-- introduction permutations are finite and consume the shared reduction budget;
-- their least tree is independent of unordered cloud source order, while one
-- name always receives one token so sharing is preserved. No local declaration
-- is executed to establish literal equality.
literalLexicalDeclarations :: Monad m => Bool -> Environment -> LiteralNames -> LiteralLocals -> Int
  -> [Syntax.Declaration] -> Syntax.Expression -> Evaluation m (Maybe LiteralTree)
literalLexicalDeclarations rigid captured initial locals depth declarations body =
  visit (0 :: Int) Map.empty initial declarations
  where
    visit _ _ names [] = do
      let introductions = List.nub (queryIntroductionNames body)
          assignments = List.permutations [0 .. length introductions - 1]
      alternatives <- mapM (\indices -> do
        tick
        let queryNames = Map.fromList
              [(name,literalNode ("letQuery:" ++ show depth ++ ":" ++ show offset) [])
              | (name,offset) <- zip introductions indices]
        target <- literalExpression rigid captured (Map.union queryNames names) locals depth False (Core.lower body)
        pure (literalNode "letBody" . pure <$> target)) assignments
      pure (case sequence alternatives of
        Just trees@(_:_) -> Just (minimum trees)
        _ -> Nothing)
    visit index slots names (declaration:rest) = do
      tick
      let expression = literalExpression rigid captured names locals depth False . Core.lower
          finish name tag value = do
            let token = Map.findWithDefault
                  (literalNode ("letLocal:" ++ show depth ++ ":" ++ show index) []) name slots
            following <- visit (index + 1) (Map.insert name token slots) (Map.insert name token names) rest
            pure (literalNode tag <$> sequence [Just token,value,following])
      case declaration of
        Syntax.Bind name value -> expression value >>= finish name "letBind"
        Syntax.Namespace name children -> do
          members <- literalDeclarations rigid captured names locals (depth + 1) children
          finish name "letNamespace" (literalNode "namespace" <$> members)
        Syntax.Spread value -> do
          member <- expression value
          following <- visit (index + 1) slots names rest
          pure (literalNode "letSpread" <$> sequence [member,following])
        Syntax.AnnotatedDeclaration _ target -> visit index slots names (target:rest)

-- | Future module bodies are syntax, not loaded modules. Walk declarations
-- sequentially: each RHS sees earlier lexical bindings, and rebinding receives
-- a distinct local token while the exported field spelling remains meaningful.
-- Namespace children start a separate lexical sequence; spreading exports adds
-- no lexical names. This mirrors futureSource without evaluating any body.
literalDeclarations :: Monad m => Bool -> Environment -> LiteralNames -> LiteralLocals -> Int
  -> [Syntax.Declaration] -> Evaluation m (Maybe [LiteralTree])
literalDeclarations rigid captured initial locals depth = visit (0 :: Int) initial
  where
    visit _ _ [] = pure (Just [])
    visit index names (declaration:rest) = do
      tick
      let expression = literalExpression rigid captured names locals depth False . Core.lower
          binding name = literalNode ("moduleLocal:" ++ show depth ++ ":" ++ show index ++ ":" ++ name) []
          finish name tree = do
            following <- visit (index + 1) (Map.insert name (binding name) names) rest
            pure ((:) <$> tree <*> following)
      case declaration of
        Syntax.Bind name value -> do
          tree <- fmap (fmap (literalNode ("bind:" ++ name) . (:[]))) (expression value)
          finish name tree
        Syntax.Namespace name children -> do
          body <- literalDeclarations rigid captured names locals (depth + 1) children
          finish name (literalNode ("namespace:" ++ name) <$> body)
        Syntax.Spread value -> do
          tree <- fmap (fmap (literalNode "spread" . (:[]))) (expression value)
          following <- visit (index + 1) names rest
          pure ((:) <$> tree <*> following)
        Syntax.AnnotatedDeclaration _ target -> visit index names (target:rest)

-- Pure name projection is structural table access, not relation application.
-- Rules and pending/contextual interfaces cannot be projected by this helper.
literalMembers :: [Value] -> String -> Maybe [Value]
literalMembers interfaces name = concat <$> mapM members interfaces
  where
    members (Sealed interface) = members interface
    members (Cloud entries) = concat <$> mapM entry entries
    members row@(Row _ _) = entry row
    members _ = Nothing
    entry (Row (StringValue key) result) = Just [result | key == name]
    entry (Row (IntegerValue _) _) = Just []
    entry (Row (Symbol _) _) = Just []
    entry (Row (Sealed key) result) = entry (Row key result)
    entry _ = Nothing

-- | Supported closed alternatives denote a set even when their stored binder
-- spellings differ. Deduplicate before invoking them, so alpha duplicates cannot
-- multiply effects. Unsupported contexts retain their separate stored identity.
-- Ground data without rules already has the ordinary inexpensive Eq contract.
-- Disjoint alternatives never require a canonical key. Other keys are computed
-- on demand and cached within this call, avoiding expansion of unrelated
-- immutable captures merely because a different pair might be duplicates.
literalUnique :: Monad m => [Value] -> Evaluation m [Value]
literalUnique values = case List.nub values of
  [] -> pure []
  [value] -> pure [value]
  distinct | not (any containsRule distinct)
             || distinctAtomicRows distinct || pairwiseDistinctValues distinct -> pure distinct
           | otherwise -> map candidateValue . reverse <$> foldM retain [] distinct
  where
    candidateValue (value,_,_) = value
    retain kept value = do
      let callable = containsRule value
          potential (previous,previousCallable,_) = (callable || previousCallable)
            && not (definitelyDifferent value previous)
      if not (any potential kept) then pure ((value,callable,Nothing):kept) else do
        tree <- literalValueIn True value
        case tree of
          Nothing -> pure ((value,callable,Just Nothing):kept)
          Just key -> do
            (duplicate,updated) <- compareCandidates potential key kept
            pure (if duplicate then updated else (value,callable,Just tree):updated)
    -- The outer Maybe distinguishes an uncomputed key from a completed proof
    -- which declined support. Cache only within this finite alternative set.
    compareCandidates _ _ [] = pure (False,[])
    compareCandidates potential key (entry@(value,callable,cached):rest)
      | not (potential entry) = do
          (duplicate,following) <- compareCandidates potential key rest
          pure (duplicate,entry:following)
      | otherwise = do
          tree <- maybe (literalValueIn True value) pure cached
          let updated = (value,callable,Just tree)
          if tree == Just key then pure (True,updated:rest) else do
            (duplicate,following) <- compareCandidates potential key rest
            pure (duplicate,updated:following)


-- | Detect nested callable syntax without evaluating its captured body.
-- Each step descends a strict child of the finite admitted value.
containsRule :: Value -> Bool
containsRule (ProducedEvidence facts result) = containsRule result || any containsRule (requirementValues facts)
containsRule (OwnedGuard facts result) = containsRule result || any containsRule (requirementValues facts)
containsRule (RuleGuard _ result) = containsRule result
containsRule Rule {} = True
containsRule (Row key result) = containsRule key || containsRule result
containsRule (Cloud members) = any containsRule members
containsRule (ContextualValue contexts result) = containsRule result || any (any containsRule . workValues) contexts
containsRule (Solved assignments result) = containsRule result || any (containsRule . snd) assignments
containsRule (Restricted conditions result) = containsRule result
  || any (\(left,right) -> containsRule left || containsRule right) conditions
containsRule (Sealed interface) = containsRule interface
containsRule (Operation _ arguments) = any containsRule arguments
containsRule _ = False

-- | Distinct primitive keys prove that no two associations are duplicates,
-- independently of their possibly large, callable or effectful outputs. This
-- structural shortcut does not compare logical, scoped or relation-valued keys.
distinctAtomicRows :: [Value] -> Bool
distinctAtomicRows values = case atomicRows values of
  Just _ -> True
  Nothing -> False

atomicRows :: [Value] -> Maybe [(Value,Value)]
atomicRows values = do
  rows <- mapM row values
  let keys = map fst rows
  if length (List.nub keys) == length keys then Just rows else Nothing
  where
    row (Row key result) | atomic key = Just (key,result)
    row _ = Nothing
    atomic IntegerValue {} = True
    atomic StringValue {} = True
    atomic Symbol {} = True
    atomic _ = False

-- | A structural discriminator can prove that alternatives differ without
-- traversing callable continuations or their captures. Operation arguments are
-- ordered, so one definitely different argument suffices. Any unsupported,
-- logical or arbitrary relational shape is unknown, never evidence of inequality.
-- Plain associations compare ordered fields; unique primitive-key tables have a
-- forced correspondence, allowing a differing field without unfolding siblings.
-- Pair traversal consumes the finite alternatives; recursive discrimination
-- consumes strict structural children or a sealed wrapper. It does not evaluate.
pairwiseDistinctValues :: [Value] -> Bool
pairwiseDistinctValues [] = True
pairwiseDistinctValues (value:rest) =
  all (definitelyDifferent value) rest && pairwiseDistinctValues rest

-- Only positive structural distinction is used to rule out a candidate;
-- anything not covered remains eligible for the full canonical proof.
definitelyDifferent :: Value -> Value -> Bool
definitelyDifferent (Sealed a) b = definitelyDifferent a b
definitelyDifferent a (Sealed b) = definitelyDifferent a b
definitelyDifferent (IntegerValue a) (IntegerValue b) = a /= b
definitelyDifferent (StringValue a) (StringValue b) = a /= b
definitelyDifferent (Symbol a) (Symbol b) = a /= b
definitelyDifferent (Operation a xs) (Operation b ys) =
  a /= b || length xs /= length ys || or (zipWith definitelyDifferent xs ys)
definitelyDifferent (Rule input output _) (Rule otherInput otherOutput _) =
  differentFixedExpression input otherInput || differentFixedExpression output otherOutput
definitelyDifferent (Row key result) (Row otherKey otherResult) =
  definitelyDifferent key otherKey || definitelyDifferent result otherResult
definitelyDifferent (Cloud xs) (Cloud ys)
  | Just left <- atomicRows xs, Just right <- atomicRows ys =
      let leftKeys = map fst left
          rightKeys = map fst right
      in length leftKeys /= length rightKeys || any (`notElem` rightKeys) leftKeys
        || any (\(key,result) -> maybe False (definitelyDifferent result) (lookup key right)) left
definitelyDifferent a b = primitive a && primitive b
  || primitive a && operation b || operation a && primitive b
  where
    primitive IntegerValue {} = True
    primitive StringValue {} = True
    primitive Symbol {} = True
    primitive _ = False
    operation Operation {} = True
    operation _ = False

-- | Fixed syntax can distinguish closures without expanding their captures.
-- Binder permutations change only unknown variable leaves. Therefore a fixed
-- difference in an ordered field survives every permutation and any contextual
-- closure wrapper. Captures and generated sharing remain unknown: those forms
-- may encode the same tree as explicit syntax. No expression is executed.
-- Recursion consumes strict syntax children or finite key-correspondence lists.
differentFixedExpression :: Core.Expression -> Core.Expression -> Bool
differentFixedExpression left right = case (fixedTag left,fixedTag right) of
  (Just a,Just b) | a /= b -> True
  (Just _,Just _) -> case (left,right) of
    (Core.Associate a b,Core.Associate c d) -> binary a b c d
    (Core.Apply a b,Core.Apply c d) -> binary a b c d
    (Core.Guard a b,Core.Guard c d) -> binary a b c d
    (Core.Not a,Core.Not b) -> differentFixedExpression a b
    (Core.Select a,Core.Select b) -> differentFixedExpression a b
    (Core.Choice xs,Core.Choice ys)
      | Just a <- literalKeyedRows xs, Just b <- literalKeyedRows ys ->
          map fst a /= map fst b || or (zipWith (\(_,x) (_,y) -> differentFixedExpression x y) a b)
    _ -> False
  _ -> False
  where
    binary a b c d = differentFixedExpression a c || differentFixedExpression b d
    fixedTag expression = case expression of
      Core.Number number -> Just ("number:" ++ show number)
      Core.Text text -> Just ("text:" ++ show text)
      Core.New -> Just "new"
      Core.Free -> Just "free"
      Core.Associate _ _ -> Just "association"
      Core.Apply _ _ -> Just "apply"
      Core.Guard {} | callableExpression expression -> Nothing
      Core.Guard _ _ -> Just "guard"
      Core.Not _ -> Just "not"
      Core.Select _ -> Just "select"
      Core.Choice members | Just _ <- literalKeyedRows members -> Just "cloud"
      _ -> Nothing

-- Pending clouds retain their original continuations. Only completed value
-- leaves admit the same positive duplicate proof as ordinary cloud members.
-- In particular no Scoped or occurrence checkpoint is evaluated or discarded.
literalUniqueWorks :: Monad m => [Work] -> Evaluation m [Work]
literalUniqueWorks works = do
  let distinct = List.nub works
  retained <- literalUnique [value | Evaluated value <- distinct]
  pure [work | work <- distinct, keep retained work]
  where
    keep retained (Evaluated value) = value `elem` retained
    keep _ _ = True

-- | This fragment has no lexical binders, unresolved variables or proof worlds.
-- Its ordinary equality agrees with the canonical literal tree.
plainData :: Value -> Bool
plainData value = case value of
  IntegerValue {} -> True
  StringValue {} -> True
  Symbol {} -> True
  Row key result -> plainData key && plainData result
  Cloud members -> all plainData members
  Operation _ arguments -> all plainData arguments
  Sealed interface -> plainData interface
  _ -> False

-- | Construct a closed subtree lazily, without eagerly sequencing a State
-- action for every immutable data child. Support validation still visits the
-- finite closed subtree; normalization of tree payloads remains lazy until a
-- comparison needs it. Clouds retain the same unordered idempotent normalization
-- as other literals.
-- The same closed-data predicate also serves direct equality; unsupported
-- constructors remain an explicit failed conversion rather than a partial case.
plainLiteralTree :: Value -> Maybe LiteralTree
plainLiteralTree value = case value of
  IntegerValue number -> Just (literalNode ("number:" ++ show number) [])
  StringValue text -> Just (literalNode ("text:" ++ show text) [])
  Symbol identifier -> Just (literalNode ("symbol:" ++ show identifier) [])
  Row key result -> (\a b -> literalNode "association" [a,b])
    <$> plainLiteralTree key <*> plainLiteralTree result
  Cloud members -> literalSet "cloud" <$> mapM plainLiteralTree members
  Operation name arguments -> literalNode ("operation:" ++ name) <$> mapM plainLiteralTree arguments
  Sealed interface -> plainLiteralTree interface
  _ -> Nothing

literalEqual :: Monad m => Value -> Value -> Evaluation m Bool
literalEqual left right
  | plainData left && plainData right = pure (left == right)
  | otherwise = do
      a <- literalValue left
      b <- literalValue right
      case (a,b) of
        (Just x, Just y)
          | x == y -> pure True
          | hasGuardOrigin x || hasGuardOrigin y -> rejectStop UnsupportedLiteralEquality
              "literal comparison retains differing whole-association guard representations"
          | otherwise -> pure False
        _ -> rejectStop UnsupportedLiteralEquality "literal comparison retains unsupported scoped context"
  where
    -- Equal canonical trees prove literal equality. A different placement of a
    -- whole-association guard alone does not prove semantic inequality, even
    -- when that guard is nested inside a relation or captured value.
    hasGuardOrigin (LiteralTree tag children) =
      "whole-rule-guards:" `List.isPrefixOf` tag || any hasGuardOrigin children


-- Logical substitutions live in immutable branch scopes, never a global store.
-- Ordered lookup skips context metadata and finds whether logical bindings
-- exist. Without substitutions all values are already resolved; preserve large
-- immutable parser streams by reference.
resolve :: Environment -> Value -> Value
resolve scope value = case envLookupGE (LogicalBinding minBound) scope of
  Just (LogicalBinding _,_) -> visit value
  _ -> value
  where
    visit current = case current of
      RuleGuard count result -> RuleGuard count (visit result)
      ProducedEvidence facts result -> ProducedEvidence facts (visit result)
      OwnedGuard facts result -> OwnedGuard facts (visit result)
      ContextualValue contexts result -> ContextualValue (map (resolveWork scope) contexts) (visit result)
      Solved bindings x ->
        let remaining = [(i, visit v) | (i,v) <- bindings, visit (Logical i) /= visit v]
            result = visit x
        in if null remaining then result else Solved remaining result
      -- A resumed module may have completed an occurrence after this closure
      -- captured its pending binding. Carry the caller's immutable completion
      -- context into the closure, keyed by occurrence rather than source name.
      -- Keep snapshots raw: traversing them would reintroduce cache cycles.
      Rule p r captured -> Rule p r
        ((mapEnvironment capturedValue (usedCapture p r captured))
          { completedBindings = Map.union (completedBindings scope) (completedBindings captured) })
      Sealed x -> Sealed (visit x)
      Operation n xs -> Operation n (map visit xs)
      Logical identifier -> case envLookup (LogicalBinding identifier) scope of
        Just (resolved:_) -> visit resolved
        _ -> current
      Row a b -> Row (visit a) (visit b)
      Cloud xs -> Cloud (List.nub (map visit xs))
      Restricted cs x -> Restricted [(visit a, visit b) | (a,b) <- cs] (visit x)
      _ -> current

    -- A closure's captured proof records describe its future applicability.
    -- Discharging them against today's caller would collapse independent
    -- alternatives and lose the facts needed by later importer refinements.
    capturedValue current = case current of
      RuleGuard count result -> RuleGuard count (capturedValue result)
      ProducedEvidence facts result -> ProducedEvidence facts (capturedValue result)
      OwnedGuard facts result -> OwnedGuard facts (capturedValue result)
      ContextualValue contexts result -> ContextualValue (map (mapWork visit) contexts) (capturedValue result)
      Solved bindings result -> Solved [(i,visit target) | (i,target) <- bindings]
        (capturedValue result)
      Restricted conditions result -> Restricted [(visit a,visit b) | (a,b) <- conditions]
        (capturedValue result)
      Row key result -> Row (capturedValue key) (capturedValue result)
      Cloud members -> Cloud (List.nub (map capturedValue members))
      Sealed interface -> Sealed (capturedValue interface)
      Operation name arguments -> Operation name (map capturedValue arguments)
      Logical identifier -> let target = visit current
        in if target == current then current else Solved [(identifier,target)] current
      _ -> visit current

logicalIds :: Value -> [Int]
logicalIds value = case value of
  RuleGuard _ result -> logicalIds result
  ProducedEvidence facts result -> logicalIds result ++ concatMap logicalIds (requirementValues facts)
  OwnedGuard facts result -> logicalIds result ++ concatMap logicalIds (requirementValues facts)
  ContextualValue contexts result -> logicalIds result ++ concatMap (concatMap logicalIds . workValues) contexts
  Solved bindings result -> logicalIds result ++ concat [i:logicalIds v | (i,v) <- bindings]
  Logical identifier -> [identifier]
  Row a b -> logicalIds a ++ logicalIds b
  Cloud xs -> concatMap logicalIds xs
  Restricted cs x -> logicalIds x ++ concat [logicalIds a ++ logicalIds b | (a,b) <- cs]
  Rule input output captured -> concatMap logicalIds (environmentValues (usedCapture input output captured))
  Operation _ xs -> concatMap logicalIds xs
  Sealed x -> logicalIds x
  _ -> []

-- | Finite structural unification. Each descent consumes syntax or a stored
-- member. Substitutions are acyclic (occurs checked) immutable branch values;
-- conditional members are checked after each candidate correspondence.
unify :: Monad m => Environment -> Value -> Value -> Evaluation m [Environment]
unify scope left right = do
  scopes <- admit scope left >>= concatMapM (`admit` right)
  concatMapM (\next -> unifyBare next (resolve next (bare left)) (resolve next (bare right))) scopes

unifyBare :: Monad m => Environment -> Value -> Value -> Evaluation m [Environment]
unifyBare scope a b = do
  let bind identifier value
        | value == Logical identifier = pure [scope]
        | identifier `elem` logicalIds value = pure []
        | otherwise = validate (envInsert (LogicalBinding identifier) [value] scope)
  case (a,b) of
    (Logical identifier, value) -> tickFor Profile.Unification >> bind identifier value
    (value, Logical identifier) -> tickFor Profile.Unification >> bind identifier value
    (Row k v, Row l w) -> unify scope k l >>= concatMapM (\next -> unify next v w)
    (Cloud xs, Cloud ys)
      | null (logicalIds a ++ logicalIds b) -> closed
      | otherwise -> unifyMembers scope xs ys
    _ | not (null (logicalIds a ++ logicalIds b)) -> rejectStop UnsupportedLiteralEquality "symbolic structural unification remains unresolved"
      | otherwise -> closed
  where
    closed = do
      equal <- literalEqual a b
      pure (if equal then [scope] else [])

unifyMembers :: Monad m => Environment -> [Value] -> [Value] -> Evaluation m [Environment]
unifyMembers scope xs ys = do
  forward <- subset scope xs ys
  concatMapM (\next -> subset next ys xs) forward
  where
    -- Set members can collapse after substitution; consume syntax, not target
    -- members. Two finite inclusion proofs preserve idempotence and symmetry.
    subset next [] _ = pure [next]
    subset next (value:rest) candidates = do
      tickFor Profile.Unification
      absent <- negateResults next [value]
      skipped <- concatMapM (\branch -> subset branch rest candidates) absent
      matched <- concatMapM (\candidate -> do
        branches <- unify next value candidate
        concatMapM (\branch -> subset branch rest candidates) branches) candidates
      pure (List.nub (skipped ++ matched))

concatMapM :: Monad m => (a -> m [b]) -> [a] -> m [b]
concatMapM action xs = concat <$> mapM action xs


-- Completed occurrence caches are machinery, not semantic predicates. Preserve
-- them explicitly while admitting only the saved assignments/restrictions.
admitSaved :: Monad m => Environment -> Environment -> Evaluation m [Environment]
admitSaved current saved = admit current
  { completedBindings = Map.union (completedBindings current) (completedBindings saved) }
  (scopeResult saved (Cloud []))

-- Contexts belong to alternatives, including conditional relation members.
-- They are never installed in a mutable substitution store.
admit :: Monad m => Environment -> Value -> Evaluation m [Environment]
admit scope value = case value of
  RuleGuard count result -> checkedRuleGuard count result >> validate scope
  ProducedEvidence facts result -> admitRequirements facts result
  OwnedGuard facts result -> admitRequirements facts result
  ContextualValue contexts result -> do
    let retained = List.nub (applicationContexts scope ++ contexts)
        next = envPending ApplicationContexts (ConstructCloud retained) scope
    validate next >>= concatMapM (`admit` result)
  Solved bindings result -> do
    scopes <- foldM (\branches (identifier,target) ->
      concatMapM (\next -> unify next (Logical identifier) target) branches) [scope] bindings
    concatMapM (`admit` result) scopes
  Restricted conditions result -> do
    let existing = contextRestrictions scope
        next = envInsert Conditions [Restricted (List.nub (existing ++ conditions)) (Cloud [])] scope
    validate next >>= concatMapM (`admit` result)
  _ -> validate scope

  where
    admitRequirements facts result = do
      scopes <- foldM (\branches fact -> concatMapM (`admitEquation` fact) branches) [scope] facts
      concatMapM (`admit` result) scopes

contextRestrictions :: Environment -> [(Value,Value)]
contextRestrictions scope = concatMap restrictionsOf (envFind [] Conditions scope)

validate :: Monad m => Environment -> Evaluation m [Environment]
validate scope = do
  possible <- and <$> mapM check (contextRestrictions scope)
  if null (applicationContexts scope) then pure (if possible then [scope] else []) else do
    tick
    let operands = concatMap (necessaryCallableOperands scope) (applicationContexts scope)
        callable = not (any noncallableOperand operands)
        retained = remainingApplicationContexts scope
        next = if null retained then envDelete ApplicationContexts scope
          else envPending ApplicationContexts (ConstructCloud retained) scope
    pure (if possible && callable then [next] else [])
  where
    check (a,b) = do
      let left = resolve scope a
          right = resolve scope b
      if left == right then pure False
        else if null (logicalIds left ++ logicalIds right) then not <$> literalEqual left right
        else pure True

scopeResult :: Environment -> Value -> Value
scopeResult scope value =
  let assignments = [(identifier, resolve scope target) | (LogicalBinding identifier,[target]) <- envToList scope]
      result = restrict (contextRestrictions scope) value
  in withApplicationContexts (remainingApplicationContexts scope)
      (if null assignments then result else Solved assignments result)

attach :: Monad m => Environment -> Value -> Evaluation m [Value]
attach scope value = do
  scopes <- admit scope value
  pure [scopeResult next (envelopeBare value) | next <- scopes]


-- | Strip ambient availability without discarding the alternative's intrinsic
-- exact evidence or explicit guard owner. Children retain their own envelopes.
envelopeBare :: Value -> Value
envelopeBare value = case value of
  ContextualValue _ result -> envelopeBare result
  Solved _ result -> envelopeBare result
  Restricted _ result -> envelopeBare result
  ProducedEvidence facts result -> producedEvidence facts (envelopeBare result)
  OwnedGuard facts result -> ownedGuard facts (envelopeBare result)
  _ -> value

producedEvidence :: [LeafRequirement] -> Value -> Value
producedEvidence [] value = value
producedEvidence facts (ProducedEvidence prior value) = ProducedEvidence (List.nub (facts ++ prior)) value
producedEvidence facts value = ProducedEvidence (List.nub facts) value

ownedGuard :: [LeafRequirement] -> Value -> Value
ownedGuard [] value = value
ownedGuard facts (OwnedGuard prior value) = OwnedGuard (List.nub (facts ++ prior)) value
ownedGuard facts value = OwnedGuard (List.nub facts) value

-- Only the envelope of this contribution is evidence; child members/captures
-- retain their own owners and cannot become evidence of their parent closure.
producedFacts :: Value -> [LeafRequirement]
producedFacts value = case value of
  ProducedEvidence facts result -> List.nub (facts ++ producedFacts result)
  ContextualValue _ result -> producedFacts result
  Solved _ result -> producedFacts result
  Restricted _ result -> producedFacts result
  _ -> []

-- | An explicit condition certifies its own outer producer and guard facts.
-- This operation is confined to the guard consumer: ordinary argument flow
-- never turns an operand's owned guard into a parent closure's requirement.
conditionEvidence :: Value -> [LeafRequirement]
conditionEvidence value = case value of
  ProducedEvidence facts result -> List.nub (facts ++ conditionEvidence result)
  OwnedGuard facts result -> List.nub (facts ++ conditionEvidence result)
  ContextualValue _ result -> conditionEvidence result
  Solved _ result -> conditionEvidence result
  Restricted _ result -> conditionEvidence result
  Logical {} -> [Existence value]
  _ -> []

-- | Discharge only existence whose operand is already a concrete value in the
-- surrounding joint world. The world's own context retains the supporting
-- substitutions; conditional cloud children never create parent obligations.
-- This is a finite filter and performs no source evaluation or allocation.
unresolvedExistences :: Environment -> [LeafRequirement] -> [LeafRequirement]
unresolvedExistences scope = filter retain
  where
    retain (Existence operand) = case bare (resolve scope operand) of
      Logical {} -> True
      _ -> False
    retain _ = True

requirementWorlds :: Monad m => [LeafRequirement] -> Evaluation m [Value]
requirementWorlds equations = do
  scopes <- foldM (\branches fact -> concatMapM (`admitEquation` fact) branches) [emptyEnvironment] equations
  pure [scopeResult scope (Cloud []) | scope <- scopes]

-- Saved output work regains its exact producer through ordinary finite leaf
-- matching after completion. Existing evaluated leaves/effects remain leaves.
producedWork :: [LeafRequirement] -> Work -> Work
producedWork equations target = foldr produce target equations
  where
    produce (Existence value) body = Guarded body (Evaluated value)
    produce (PositiveEquation left right) body =
      Application (ConstructRow (Evaluated left) body) (Evaluated right)
    produce (NegativeEquation left right) body =
      Application (ConstructRow (Evaluated (Cloud [])) body)
        (Complement (Application (ConstructRow (Evaluated left) (Evaluated (Cloud []))) (Evaluated right)))

-- Raw requirements use ordinary admission/unification; no resolved ambient
-- restriction is promoted into this channel. Existence supplies only directed
-- support: admission never chooses a payload or executes its source again.
admitEquation :: Monad m => Environment -> LeafRequirement -> Evaluation m [Environment]
admitEquation scope (Existence value) = admit scope value
admitEquation scope (PositiveEquation left right) = unify scope left right
admitEquation scope (NegativeEquation left right) = admit scope (Restricted [(left,right)] (Cloud []))

-- | An explicit guard owns both successful previews and its unfinished target.
-- Its condition is stored as already evaluated exact evidence, so resumption
-- never repeats the original condition's allocation or effects. A still-stopped
-- target recreates this same one guard frame rather than nesting another one.
retainOwned :: Monad m => [LeafRequirement] -> Inspection -> Evaluation m Inspection
retainOwned [] result = pure result
retainOwned facts wrapped@(CallInspection _ _) = mapCallInspection (retainOwned facts) wrapped
retainOwned facts result = pure (carryInspectionProducer result (case result of
  CompleteInspection values -> CompleteInspection (map (ownedGuard facts) values)
  StoppedInspection saved -> StoppedInspection (retain saved)
  MixedInspection values saved -> MixedInspection (map (ownedGuard facts) values) (retain saved)))
  where
    retain (SavedLookup work scope) = SavedLookup
      (Guarded work (Evaluated (producedEvidence facts (Cloud [])))) scope

retainProduced :: Monad m => [LeafRequirement] -> Inspection -> Evaluation m Inspection
retainProduced [] result = pure result
retainProduced facts wrapped@(CallInspection _ _) = mapCallInspection (retainProduced facts) wrapped
retainProduced facts result = pure (carryInspectionProducer result (case result of
  CompleteInspection values -> CompleteInspection (map (producedEvidence facts) values)
  StoppedInspection (SavedLookup work scope) -> StoppedInspection (SavedLookup (producedWork facts work) scope)
  MixedInspection values (SavedLookup work scope) -> MixedInspection
    (map (producedEvidence facts) values) (SavedLookup (producedWork facts work) scope)))


restrictionsOf :: Value -> [(Value, Value)]
restrictionsOf (ContextualValue _ x) = restrictionsOf x
restrictionsOf (Solved _ x) = restrictionsOf x
restrictionsOf (Restricted cs x) = cs ++ restrictionsOf x
restrictionsOf _ = []

bare :: Value -> Value
bare (ProducedEvidence _ x) = bare x
bare (OwnedGuard _ x) = bare x
bare (ContextualValue _ x) = bare x
bare (Solved _ x) = bare x
bare (Restricted _ x) = bare x
bare x = x

restrict :: [(Value, Value)] -> Value -> Value
restrict [] x = x
restrict cs (Restricted ds x) = Restricted (List.nub (cs ++ ds)) x
restrict cs x = Restricted (List.nub cs) x

-- | Import authority is a captured lexical capability, not a consequence of
-- rendering a local declaration. Nested modules establish their own boundary;
-- namespaces and local declarations inherit the enclosing one. Finite syntax
-- descent detects the need without evaluating imports or captured values.
needsModuleAuthority :: Core.Expression -> Bool
needsModuleAuthority expression = case expression of
  Core.Import {} -> True
  Core.Module {} -> False
  Core.Let declarations body -> any declarationNeeds declarations || needsModuleAuthority (Core.lower body)
  Core.Associate input output -> children input output
  Core.Apply function argument -> children function argument
  Core.Collect h cs -> any needsModuleAuthority (h:cs)
  Core.Choice members -> any needsModuleAuthority members
  Core.Guard target condition -> children target condition
  Core.Not target -> needsModuleAuthority target
  Core.Select target -> needsModuleAuthority target
  Core.Share _ computation body -> children computation body
  _ -> False
  where
    children left right = needsModuleAuthority left || needsModuleAuthority right
    declarationNeeds declaration = case declaration of
      Syntax.Bind _ value -> needsModuleAuthority (Core.lower value)
      Syntax.Namespace _ declarations -> any declarationNeeds declarations
      Syntax.Spread value -> needsModuleAuthority (Core.lower value)
      Syntax.AnnotatedDeclaration _ target -> declarationNeeds target

capturedModuleAuthority :: Core.Expression -> Core.Expression -> Environment -> Bool
capturedModuleAuthority input output captured = envMember ModuleScope captured
  && (needsModuleAuthority input || needsModuleAuthority output)

-- | Only references used by a closure are semantic captures; an unrelated
-- lexical variable must not trigger an occurs check or appear in inspection.
usedCapture :: Core.Expression -> Core.Expression -> Environment -> Environment
usedCapture input output environment =
  let direct = envFilter wanted environment
      identifiers = List.nub (concatMap logicalIds (environmentValues direct))
      relevant work = any (`elem` identifiers)
        (concatMap logicalIds (necessaryCallableOperands emptyEnvironment work))
      retained key _ = case key of
        Source _ -> maybe False relevant (Map.lookup key (pendingBindings environment))
        _ -> False
      captured = envUnion direct (envFilter retained environment)
      contexts = filter relevant (applicationContexts environment)
  in if null contexts then captured else envPending ApplicationContexts (ConstructCloud contexts) captured

  where
    locals = localNames input
    references = names input ++ names output
    wanted (Source [name]) _ = name `notElem` locals && any ((== [name]) . take 1) references
    wanted (Source path) _ = path `elem` references || any (\reference -> take 1 reference == path) references
    wanted (Generated identifier) _ = identifier `elem` (generated input ++ generated output)
    wanted ModuleScope _ = needsModuleAuthority input || needsModuleAuthority output
    wanted _ _ = False
    generated node = case node of
      Core.Local identifier -> [identifier]
      Core.Associate p r -> generated p ++ generated r
      Core.Apply f a -> generated f ++ generated a
      Core.Collect h cs -> concatMap generated (h:cs)
      Core.Choice xs -> concatMap generated xs
      Core.Guard x c -> generated x ++ generated c
      Core.Not x -> generated x
      Core.Select x -> generated x
      Core.Share identifier x y -> generated x ++ filter (/= identifier) (generated y)
      Core.Import _ target -> generated target
      _ -> []
    names node = case node of
      Core.Name path -> [path]
      Core.Associate p r -> filter (\path -> take 1 path `notElem` map pure (localNames p)) (names p ++ names r)
      Core.Apply f a -> names f ++ names a
      Core.Collect h cs -> filter (\path -> take 1 path `notElem` map pure (concatMap expressionLocalNames cs)) (concatMap names (h:cs))
      Core.Choice xs -> concatMap names xs
      Core.Guard x c -> names x ++ names c
      Core.Not x -> names x
      Core.Select x -> names x
      Core.Share _ x y -> names x ++ names y
      Core.Import _ target -> names target
      Core.Let declarations body -> declarationNames [] (declarations ++ [Syntax.Spread body])
      Core.Module _ declarations -> declarationNames [] declarations
      _ -> []
    declarationNames _ [] = []
    declarationNames local (declaration:rest) =
      let visible paths = filter (\path -> take 1 path `notElem` map pure local) paths
          remaining bound = declarationNames (bound ++ local) rest
      in case declaration of
        Syntax.Bind name expression -> visible (names (Core.lower expression)) ++ remaining [name]
        Syntax.Namespace name children -> visible (declarationNames [] children) ++ remaining [name]
        Syntax.Spread expression -> visible (names (Core.lower expression)) ++ remaining []
        Syntax.AnnotatedDeclaration _ target -> declarationNames local (target:rest)

-- Project proof substitutions away only after the query, retaining conditional
-- members and all variables that still occur in successful result data.
project :: Value -> Value
project = projectInScope Set.empty

-- | Projection at a lexical extraction boundary retains solved support for
-- existing public logical identities. Other proof substitutions remain local
-- and are eliminated exactly as in closed value projection. No new identity is
-- allocated, and each recursive step visits a strict value child.
projectInScope :: Set.Set Int -> Value -> Value
projectInScope external = projectIn emptyEnvironment
  where
    -- Only the extracted contribution is projected. Capture environments and
    -- cloud-member scopes keep their immutable future applicability identities.
    projectIn inherited value = case value of
      ProducedEvidence facts result ->
        let scope = outerScope inherited result
        in producedEvidence (projectFacts scope facts) (projectIn scope result)
      OwnedGuard facts result ->
        let scope = outerScope inherited result
        in ownedGuard (projectFacts scope facts) (projectIn scope result)
      ContextualValue contexts result -> ContextualValue contexts (projectIn inherited result)
      Solved bindings result ->
        let scope = envUnion (envFromList [(LogicalBinding i,[v]) | (i,v) <- bindings]) inherited
            retained = [(i,resolve scope v) | (i,v) <- bindings, Set.member i external]
            projected = projectIn scope (resolve scope result)
        in if null retained then projected else Solved retained projected
      Restricted conditions result ->
        let pending = [(a,b) | (a,b) <- conditions, not (null (logicalIds a ++ logicalIds b))]
        in restrict pending (projectIn inherited result)
      Row a b -> Row (projectIn inherited a) (projectIn inherited b)
      Cloud xs -> Cloud (List.nub (map (projectMember inherited) xs))
      Sealed x -> Sealed (projectIn inherited x)
      _ -> value
    outerScope inherited value = case value of
      Solved bindings result -> outerScope
        (envUnion (envFromList [(LogicalBinding i,[v]) | (i,v) <- bindings]) inherited) result
      ProducedEvidence _ result -> outerScope inherited result
      OwnedGuard _ result -> outerScope inherited result
      ContextualValue _ result -> outerScope inherited result
      Restricted _ result -> outerScope inherited result
      _ -> inherited
    projectFacts scope facts = List.nub (concatMap projectFact facts)
      where
        projectFact fact@(Existence operand) = case bare (resolve scope operand) of
          Logical {} -> [fact]
          _ -> []
        projectFact fact = case mapLeafRequirement (resolve scope) fact of
          PositiveEquation a b | a /= b -> [PositiveEquation a b]
          NegativeEquation a b | a == b || not (null (logicalIds a ++ logicalIds b)) -> [NegativeEquation a b]
          _ -> []
    projectMember _ x@(ProducedEvidence _ _) = x
    projectMember _ x@(OwnedGuard _ _) = x
    projectMember _ x@(ContextualValue _ _) = x
    projectMember _ x@(Solved _ _) = x
    projectMember _ x@(Restricted _ _) = x
    projectMember inherited (Row a b) = Row (projectIn inherited a) (projectIn inherited b)
    projectMember inherited x = projectIn inherited x

contextual :: Value -> Bool
contextual ProducedEvidence {} = True
contextual OwnedGuard {} = True
contextual ContextualValue {} = True
contextual Solved {} = True
contextual Restricted {} = True
contextual _ = False

contextsPure :: Value -> [Environment]
contextsPure value = [collect value]
  where
    collect (ProducedEvidence facts result) = collectRequirements facts result
    collect (OwnedGuard facts result) = collectRequirements facts result
    collect (ContextualValue contexts result) =
      let scope = collect result
      in envPending ApplicationContexts (ConstructCloud (List.nub (contexts ++ applicationContexts scope))) scope
    collect (Solved bindings result) = envUnion
      (envFromList [(LogicalBinding identifier,[target]) | (identifier,target) <- bindings]) (collect result)
    collect (Restricted conditions result) = envInsert Conditions [Restricted conditions (Cloud [])] (collect result)
    collect _ = emptyEnvironment
    -- This view extracts already represented outer scopes; intrinsic
    -- envelopes stay on their value contribution and are admitted by 'admit'.
    -- Never manufacture substitutions from their equations here.
    collectRequirements _ result = collect result

-- | Complement a finite disjunction of successful joint contexts. A negative
-- obligation is a disequality of whole tuples, not a list of coordinatewise
-- exclusions. Distributing complements over alternatives is finite; every
-- unification consumes the common mandatory budget.
negateResults :: Monad m => Environment -> [Value] -> Evaluation m [Environment]
negateResults scope answers = foldM complement [scope] answers
  where
    complement branches answer = concatMapM (\branch -> negateAnswer branch answer) branches

negateAnswer :: Monad m => Environment -> Value -> Evaluation m [Environment]
negateAnswer _ answer | not (contextual answer) = pure []
negateAnswer scope answer = do
  tick
  -- Resumption can wrap a saved witness in newer facts. Admit the complete
  -- nested context before complementing it; a raw map union could overwrite an
  -- inconsistent older assignment and turn an impossible witness into success.
  contexts <- admit scope answer
  -- An unresolved existence dependency has no equation whose finite complement
  -- represents its absence. An inherited strict callable obligation does prove
  -- its callee's existence, though not its result's existence. Read only the
  -- caller's common necessary operands: an answer-local obligation cannot
  -- certify its own guard. This finite envelope walk executes no saved work.
  let inheritedCallees = concatMap (necessaryCallableOperands scope) (applicationContexts scope)
      unresolvedExistence context (Existence value) = case bare (resolve context value) of
        logical@Logical {} -> logical `notElem` map (bare . resolve context) inheritedCallees
        _ -> False
      unresolvedExistence _ _ = False
  if any (\context -> any (unresolvedExistence context) (conditionEvidence answer)) contexts
    then rejectStop UnsupportedMatching "complement of unresolved existence remains unresolved"
    else pure ()
  -- Negation is relative to the caller's world. A retained obligation already
  -- present there is an assumption, not a new predicate to complement. Exact
  -- work membership is a conservative entailment check; novel obligations
  -- still require reusable stopped work at the inspection boundary.
  let inherited = remainingApplicationContexts scope
  if any (any (`notElem` inherited) . remainingApplicationContexts) contexts
    then rejectStop UnsupportedMatching "complement of unresolved application context remains unresolved"
    else pure ()
  let negateContext branch context = do
        let eqs = [(resolve branch (Logical i), resolve branch v)
              | (LogicalBinding i,[v]) <- envToList context,
                resolve branch (Logical i) /= resolve branch v]
            neq = [(resolve branch a, resolve branch b)
              | (a,b) <- contextRestrictions context]
        unequal <- if null eqs then pure [] else do
          let tuple values = Cloud [Row (IntegerValue i) value | (i,value) <- zip [0..] values]
              condition = (tuple (map fst eqs), tuple (map snd eqs))
          admit branch (Restricted [condition] (Cloud []))
        equal <- concatMapM (\(a,b) -> unify branch a b) neq
        pure (unequal ++ equal)
  foldM (\branches context -> concatMapM (\branch -> negateContext branch context) branches)
    [scope] contexts

-- Independent construction is evaluated once before distributing immutable
-- worlds. This is a dependency proof, not positional replay of effect traces.
independent :: Environment -> Core.Expression -> Bool
independent environment expression = all (null . logicalIds) (environmentValues (usedCapture (Core.Choice []) expression environment))

-- | Retain a requirement's direct support separately from ambient facts used
-- to derive its alternatives. Overlapping supports are not merged: doing so
-- would make an independent disjunct depend on the existence of its sibling.
retainRefinement :: [Int] -> [Value] -> Environment -> Environment
retainRefinement identifiers contexts = envInsert (Refinement (List.sort (List.nub identifiers))) contexts

expressionLogicalIds :: Environment -> Core.Expression -> [Int]
expressionLogicalIds environment expression = List.nub (dependencies expression)
  where
    dependencies node = case node of
      Core.Name name -> concatMap logicalIds (namedValues environment name)
      Core.Apply f x -> dependencies f ++ dependencies x
      Core.Associate p r -> dependencies p ++ dependencies r
      Core.Collect h cs -> concatMap dependencies (h:cs)
      Core.Choice members -> concatMap dependencies members
      Core.Guard target condition
        | definitelyAbsent environment condition -> dependencies condition
        | otherwise -> dependencies target ++ dependencies condition
      Core.Not condition -> dependencies condition
      Core.Select operand -> dependencies operand
      _ -> concatMap logicalIds (environmentValues (usedCapture (Core.Choice []) node environment))
    namedValues scope name = case envLookup (Source name) scope of
      Just values -> values
      Nothing -> case Map.lookup (Source name) (pendingBindings scope) of
        Just work -> workValues work
        Nothing -> case name of
          root:members@(_:_) -> descend (bindingWork scope (Source [root])) members
          _ -> []
    descend (BindingOccurrence _ _ target) members = descend target members
    descend work [] = workValues work
    descend (ModuleExports _ _ keys captured) (key:rest) =
      descend (moduleMemberWork keys captured (StringValue key)) rest
    descend (Evaluated value) members = selectValue value members
    descend (Alternatives works) members = concatMap (\work -> descend work members) works
    descend (ConstructCloud works) members = concatMap (\work -> descend work members) works
    descend (ConstructRow (Evaluated (StringValue key)) result) (member:rest)
      | key == member = descend result rest
      | otherwise = []
    descend work _ = workValues work
    selectValue value [] = [value]
    selectValue (Sealed interface) members = selectValue interface members
    selectValue (ContextualValue _ result) members = selectValue result members
    selectValue (Solved bindings result) members =
      selectValue (resolve (envFromList [(LogicalBinding i,[v]) | (i,v) <- bindings]) result) members
    selectValue (Restricted _ result) members = selectValue result members
    selectValue (Cloud values) members = concatMap (\value -> selectValue value members) values
    selectValue (Row (StringValue key) result) (member:rest)
      | key == member = selectValue result rest
      | otherwise = []
    selectValue _ _ = []

-- | At an observation boundary, specialize conditional members jointly against
-- the surviving worlds. During construction these facts stay on individual
-- contributions, so later contradictions cannot erase independent members.
observeRefinements :: Monad m => Environment -> Value -> Evaluation m [Value]
observeRefinements environment value =
  refineStored (envFilter (\key _ -> case key of Refinement _ -> True; _ -> False) environment) value

refinementEntries :: Environment -> [([Int], [Value])]
refinementEntries environment = [(ids,contexts) | (Refinement ids,contexts) <- envToList environment]

-- | Follow directed supports separately in each alternative. Every descent
-- consumes one requirement record, and structural admission uses the existing
-- finite budget. No branch is replaced by a chosen satisfiability witness.
refineContexts :: Monad m => Environment -> [([Int], [Value])] -> Value -> Evaluation m [Value]
refineContexts scope pending value =
  let identifiers = logicalIds value
      relevant = [(ids,contexts) | (ids,contexts) <- pending, any (`elem` identifiers) ids]
  in case relevant of
    [] -> attach scope value
    (ids,contexts):_ -> concatMapM (\context -> do
      next <- admit scope context
      concatMapM (\branch -> do
        answers <- attach branch value
        concatMapM (refineContexts branch (filter ((/= ids) . fst) pending)) answers) next) contexts

-- | Specialize saved data at its contribution boundaries. A cloud retains its
-- surviving members and a rule retains its interface until a captured value is
-- actually demanded. Proof wrappers retain existence dependencies even when
-- their payload has become a ground value.
refineStored :: Monad m => Environment -> Value -> Evaluation m [Value]
refineStored environment value | not (hasRefinements environment) = pure [scopeResult environment value]
refineStored environment value = do
  tick
  case value of
    RuleGuard count result -> map (RuleGuard count) <$> refineStored environment result
    Cloud members -> do
      retained <- concatMapM (refineStored environment) members
      pure [Cloud (List.nub retained)]
    Row key result -> do
      keys <- refineStored environment key
      results <- refineStored environment result
      concatMapM (\(left,right) -> do
        scopes <- admit environment left >>= concatMapM (`admit` right)
        pure [scopeResult scope (Row (envelopeBare left) (envelopeBare right))
          | scope <- scopes]) [(left,right) | left <- keys, right <- results]
    Rule input output captured -> do
      let updated = envUnion refinements captured
      specialized <- traverseEnvironment (concatMapM (refineStored updated)) (usedCapture input output captured)
      pure [Rule input output (envUnion refinements specialized)]
    Sealed interface -> map Sealed <$> refineStored environment interface
    _ -> do
      refineContexts environment (refinementEntries environment) value
  where
    refinements = envFilter (\key _ -> case key of Refinement _ -> True; _ -> False) environment

hasRefinements :: Environment -> Bool
hasRefinements environment = case envLookupGE (Refinement []) environment of
  Just (Refinement _, _) -> True
  _ -> False

-- A single source call under several logical worlds must not replay nominal
-- allocation. Until structural occurrence sharing covers dependent calls,
-- retain the existing refusal boundary before invoking any alternative.
checkConstructedCallAllocation :: Monad m => [Value] -> [Value] -> Evaluation m ()
checkConstructedCallAllocation functions arguments
  | length arguments > 1 && any contextual arguments = do
      allocating <- or <$> mapM callableMayAllocate functions
      if allocating then rejectStop AllocationDependency "allocation in a call under distinct logical contexts requires structural occurrence sharing"
        else pure ()
  | otherwise = pure ()

mayAllocate :: Monad m => Environment -> Core.Expression -> Evaluation m Bool
mayAllocate environment expression = do
  tick
  let children = fmap or . mapM (mayAllocate environment)
      value (RuleGuard _ target) = value target
      value (ProducedEvidence _ target) = value target
      value (OwnedGuard _ target) = value target
      value (Rule p r captured) = (||) <$> mayAllocate captured p <*> mayAllocate captured r
      value (Cloud xs) = or <$> mapM value xs
      value (Row a b) = (||) <$> value a <*> value b
      value (Sealed x) = value x
      value (ContextualValue _ x) = value x
      value (Solved _ x) = value x
      value (Restricted _ x) = value x
      value (Operation _ arguments) = or <$> mapM value arguments
      value _ = pure False
  case expression of
    Core.New -> pure True
    Core.Free -> pure True
    Core.Name name -> case envLookup (Source name) environment of
      Just values -> or <$> mapM value values
      Nothing -> pure (length name > 1)
    Core.Local identifier -> or <$> mapM value (envFind [] (Generated identifier) environment)
    Core.Associate p r | binds p -> pure False
                       | otherwise -> children [p,r]
    Core.Apply f a -> do
      constructing <- children [f,a]
      calling <- callMayAllocate environment f
      pure (constructing || calling)
    Core.Collect h cs -> children (h:cs)
    Core.Choice xs -> children xs
    Core.Guard {} | Just (input, _) <- guardedAssociation expression, binds input -> pure False
    Core.Guard x c -> children [x,c]
    Core.Not x -> children [x]
    Core.Select x -> children [x]
    Core.Share _ x y -> children [x,y]
    Core.Let {} -> pure True
    Core.Module _ _ -> pure True
    Core.Import _ _ -> pure True
    _ -> pure False

-- Construction purity and call purity differ: returning a Rule is not executing
-- its body, while a literal table lookup never executes a stored output value.
callMayAllocate :: Monad m => Environment -> Core.Expression -> Evaluation m Bool
callMayAllocate environment expression = case expression of
  Core.Associate input output | binds input -> mayAllocate environment output
                              | otherwise -> pure False
  Core.Collect h cs -> or <$> mapM (callMayAllocate environment) (h:cs)
  Core.Choice members -> or <$> mapM (callMayAllocate environment) members
  Core.Select operand -> callMayAllocate environment operand
  Core.Guard target _ -> callMayAllocate environment target
  Core.Name name -> maybe (pure True) (fmap or . mapM callableMayAllocate) (envLookup (Source name) environment)
  Core.Local identifier -> maybe (pure True) (fmap or . mapM callableMayAllocate) (envLookup (Generated identifier) environment)
  Core.Number _ -> pure False
  Core.Text _ -> pure False
  _ -> not <$> stableExpression environment expression

-- | Inspect a constructed callable without running its body. Traversal follows
-- finite values and captured nonrecursive definitions; recursive analysis uses
-- the same mandatory evaluation budget as 'mayAllocate'.
callableMayAllocate :: Monad m => Value -> Evaluation m Bool
callableMayAllocate value = case value of
  RuleGuard _ result -> callableMayAllocate result
  ProducedEvidence _ result -> callableMayAllocate result
  OwnedGuard _ result -> callableMayAllocate result
  Rule input output captured -> (||) <$> matchingMayAllocate captured input <*> mayAllocate captured output
  Cloud members -> or <$> mapM callableMayAllocate members
  Sealed x -> callableMayAllocate x
  ContextualValue _ x -> callableMayAllocate x
  Solved _ x -> callableMayAllocate x
  Restricted _ x -> callableMayAllocate x
  Logical _ -> pure True
  Operation _ arguments -> or <$> mapM argumentMayAllocate arguments
  _ -> pure False
  where
    argumentMayAllocate argument = case argument of
      Rule input output captured -> (||) <$> mayAllocate captured input <*> mayAllocate captured output
      Cloud members -> or <$> mapM argumentMayAllocate members
      Row a b -> (||) <$> argumentMayAllocate a <*> argumentMayAllocate b
      RuleGuard _ x -> argumentMayAllocate x
      ProducedEvidence _ x -> argumentMayAllocate x
      OwnedGuard _ x -> argumentMayAllocate x
      ContextualValue _ x -> argumentMayAllocate x
      Solved _ x -> argumentMayAllocate x
      Restricted _ x -> argumentMayAllocate x
      Sealed x -> argumentMayAllocate x
      Operation _ arguments -> or <$> mapM argumentMayAllocate arguments
      _ -> pure False

-- | Normalize proof contexts relative to their lexical ancestors. Contexts on
-- cloud members describe conditional presence, so contradictions remove that
-- member, not the enclosing cloud. Ancestor facts are not copied into children:
-- this is essential for stable reconstruction after guards are evaluated again.
-- The traversal decreases the finite value tree; admitting an acyclic context
-- uses the existing budgeted structural unifier. No evaluation or allocation is
-- replayed here.
normalizeContext :: Monad m => Environment -> Value -> Evaluation m [Value]
normalizeContext inherited value = do
  tick
  scopes <- admit inherited value
  concatMapM (\scope -> do
    normalized <- normalizeBare scope (resolve scope (envelopeBare value))
    pure (map (contextDelta inherited scope) normalized)) scopes

normalizeBare :: Monad m => Environment -> Value -> Evaluation m [Value]
normalizeBare scope value = case value of
  RuleGuard count result -> do
    _ <- checkedRuleGuard count result
    map (RuleGuard count) <$> normalizeBare scope result
  ProducedEvidence facts result -> map (producedEvidence (unresolvedExistences scope facts)) <$> normalizeBare scope result
  OwnedGuard facts result -> map (ownedGuard (unresolvedExistences scope facts)) <$> normalizeBare scope result
  Cloud members -> do
    normalized <- concatMapM (normalizeContext scope) members
    pure [Cloud (List.nub normalized)]
  Row key result -> do
    keys <- normalizeContext scope key
    concatMapM (\normalizedKey -> do
      keyScopes <- admit scope normalizedKey
      concatMapM (\keyScope -> do
        results <- normalizeContext keyScope result
        concatMapM (\normalizedResult -> do
          resultScopes <- admit keyScope normalizedResult
          pure [contextDelta scope next (Row (resolve next (envelopeBare normalizedKey)) (resolve next (envelopeBare normalizedResult)))
            | next <- resultScopes]) results) keyScopes) keys
  Sealed interface -> map Sealed <$> normalizeContext scope interface
  Rule input output captured -> do
    normalized <- traverseEnvironment (concatMapM (normalizeContext emptyEnvironment)) (usedCapture input output captured)
    pure [Rule input output normalized]
  Operation name arguments -> do
    -- Runtime descriptions are inert values. Contexts in their arguments stay
    -- attached; the strict driver remains responsible for rejecting them.
    normalized <- mapM (normalizeContext scope) arguments
    case mapM one normalized of
      Just xs -> pure [Operation name xs]
      Nothing -> rejectStop UnsupportedNormalization "runtime argument normalization has multiple joint alternatives"
  _ -> pure [value]
  where
    one [x] = Just x
    one _ = Nothing

contextDelta :: Environment -> Environment -> Value -> Value
contextDelta inherited scope value =
  let assignments = [(identifier, resolve scope target)
        | (LogicalBinding identifier,[target]) <- envToList scope,
          resolve inherited (Logical identifier) /= resolve scope target]
      before = [(resolve scope a, resolve scope b) | (a,b) <- contextRestrictions inherited]
      conditions = List.nub [(resolve scope a, resolve scope b)
        | (a,b) <- contextRestrictions scope,
          let left = resolve scope a,
          let right = resolve scope b,
          not (null (logicalIds left ++ logicalIds right)),
          (left,right) `notElem` before, (right,left) `notElem` before]
      result = restrict conditions value
      contexts = [work | work <- remainingApplicationContexts scope,
        work `notElem` remainingApplicationContexts inherited]
  in withApplicationContexts contexts
      (if null assignments then result else Solved assignments result)

-- | Mode, phase and counters have one owner below the fault layer. Each
-- successful existing tick updates a strict fixed-size record directly: no
-- per-tick continuation instruction is copied through the free instruction tree.
-- Disabled ticks take one flag branch and preserve the same Observation value.
-- Additional work is constant per tick, so the evaluator termination argument
-- remains its finite existing reduction budget. No source or scope is retained.
disabledObservation :: Observation
disabledObservation = Observation False Profile.SourceLoading Profile.emptyProfile

recordReduction :: Profile.Operation -> Observation -> Observation
recordReduction operation observation@(Observation enabled phase profile)
  | enabled = Observation True phase (Profile.record phase operation profile)
  | otherwise = observation

beginPhase :: Monad m => Profile.Phase -> Evaluation m ()
beginPhase phase = Trans.lift (Trans.lift (Trans.lift (State.modify' change)))
  where
    change observation@(Observation enabled _ profile)
      | enabled = Observation True phase profile
      | otherwise = observation

inspectionSteps :: Monad m => Observation -> InspectionOptions -> Syntax.Program -> Syntax.Expression
  -> EvaluationSteps m (Either EvaluationFault (InspectionReport, EvaluationState), Observation)
inspectionSteps observation options program expression = State.runStateT (Except.runExceptT (Reader.runReaderT
  (State.runStateT (inspectionAction program expression) (initialEvaluationState options)) UnavailableSource)) observation

-- The snapshot on Checkpoint is read immediately before yielding; continuing
-- retains this same inner StateT state and cannot replay earlier observations.
collectProfile :: Monad m => Fresh.Source m
  -> (EvaluationSteps m (a, Observation) -> m b) -> EvaluationSteps m (a, Observation) -> m (b, Profile.Profile)
collectProfile allocator finish step = case step of
  AllocateIdentity continue -> allocator >>= collectProfile allocator finish . continue
  Finished (_,Observation _ _ profile) -> done profile
  Checkpoint _ _ (Observation _ _ profile) _ _ -> done profile
  where
    done profile = do
      answer <- finish step
      pure (answer,profile)

inspectValuesDetailedProfiledWith :: Monad m => Fresh.Source m -> InspectionOptions
  -> Syntax.Program -> Syntax.Expression -> m (Either InspectionFailure InspectionReport, Profile.Profile)
inspectValuesDetailedProfiledWith allocator options program expression
  | not (validInspectionOptions options) = pure (Left invalidOptionsFailure, Profile.emptyProfile)
  | otherwise = collectProfile allocator (driveInspection allocator options)
      (inspectionSteps (Observation True Profile.SourceLoading Profile.emptyProfile) options program expression)

boundedProfiled :: Evaluation Identity.Identity a -> (Either String a, Profile.Profile)
boundedProfiled action = Identity.runIdentity $ collectProfile Fresh.unavailable finish
  (State.runStateT (Except.runExceptT (Reader.runReaderT
    (State.evalStateT action (initialEvaluationState defaultInspectionOptions)) UnavailableSource))
      (Observation True Profile.Reconstruction Profile.emptyProfile))
  where
    finish (Finished (answer,_)) = pure (either (\(EvaluationFault failure _) -> Left (failureMessage failure)) Right answer)
    finish _ = pure (Left (failureMessage resourceFailure))
