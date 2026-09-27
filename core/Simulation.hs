module Simulation
  ( runBot
  ) where

import Control.Exception (evaluate, throwIO)
import qualified Game
import Randomness (Generator, sampleBernoulli)
import Strategy (Bot (..), Plan (..))

-- | Execute a target bot against an opponent using a runner-supplied maximum
-- simulation depth. Runtime exceptions deliberately propagate to the runner.
runBot :: Int -> Generator -> Bot -> Bot -> IO (Game.Action, Generator)
runBot maximumDepth generator target opponent
  | maximumDepth < 0 = throwIO (userError "simulation depth must be non-negative")
  | otherwise = runAt maximumDepth generator target opponent

runAt :: Int -> Generator -> Bot -> Bot -> IO (Game.Action, Generator)
runAt depth generator (Bot choosePlan) opponent = do
  initialPlan <- evaluate (choosePlan opponent)
  runPlan depth generator initialPlan

runPlan :: Int -> Generator -> Plan -> IO (Game.Action, Generator)
runPlan _ generator (Return action) = do
  -- Action has no fields, so evaluating it to WHNF evaluates it completely.
  evaluatedAction <- evaluate action
  pure (evaluatedAction, generator)
runPlan depth generator (Coin probability continue) = do
  (outcome, nextGenerator) <- evaluate (sampleBernoulli probability generator)
  evaluatedOutcome <- evaluate outcome
  evaluatedGenerator <- evaluate nextGenerator
  nextPlan <- evaluate (continue evaluatedOutcome)
  runPlan depth evaluatedGenerator nextPlan
runPlan depth generator (Simulate target counterfactual continue)
  | depth == 0 = resume Nothing generator
  | otherwise = do
      -- Only the child loses depth. The continuation resumes at this caller's
      -- original depth, while retaining randomness consumed by the child.
      (childAction, nextGenerator) <-
        runAt (depth - 1) generator target counterfactual
      evaluatedGenerator <- evaluate nextGenerator
      resume (Just childAction) evaluatedGenerator
  where
    resume result nextGenerator = do
      nextPlan <- evaluate (continue result)
      runPlan depth nextGenerator nextPlan
