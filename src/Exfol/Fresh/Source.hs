-- | Platform-independent fresh-identity capability. The evaluator depends on
-- this contract, not on a particular host's entropy implementation.
module Exfol.Fresh.Source (Source, unavailable) where

import qualified Data.UUID.Types as UUID

-- | Produce one candidate or an explicit allocation failure. Providers must
-- terminate; the evaluator checks uniqueness and never retries candidates.
type Source m = m (Either String UUID.UUID)

-- | Pure evaluation cannot invent fresh nominal identities.
unavailable :: Applicative m => Source m
unavailable = pure (Left "No UUID source supplied; use evaluateProgramWith or evaluateExpressionWith")
