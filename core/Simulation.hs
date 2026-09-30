{-# LANGUAGE Safe #-}

module Simulation
  ( simulate
  , runBot
  ) where

import Control.Exception (evaluate, throwIO)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import qualified Game
import Randomness (Generator, sampleBernoulli)
import Strategy
  ( Bot (..)
  , Env (..)
  , StrategyM (..)
  )

-- | Simulate a target against a supplied counterfactual opponent. The
-- operation reads its environment when it runs, so a computation captured in
-- a counterfactual bot cannot retain an ancestor's larger depth allowance.
simulate :: Bot -> Bot -> StrategyM (Maybe Game.Action)
simulate target counterfactual =
  HiddenM $ \environment ->
    case remainingSimulationDepth environment of
      0 -> pure Nothing
      depth -> do
        -- The child receives one less depth. The caller's monadic continuation
        -- still runs with the original environment.
        childAction <-
          runAt
            environment {remainingSimulationDepth = depth - 1}
            target
            counterfactual
        pure (Just childAction)

-- | Execute a target bot against an opponent using a runner-supplied maximum
-- simulation depth and initial random generator. Runtime exceptions
-- deliberately propagate to the runner.
runBot :: Integer -> Generator -> Bot -> Bot -> IO (Game.Action, Generator)
runBot maximumDepth generator target opponent
  | maximumDepth < 0 = throwIO (userError "simulation depth must be non-negative")
  | otherwise = do
      generatorReference <- newIORef generator
      let environment =
            Env
              { remainingSimulationDepth = maximumDepth
              , runCoinOperation = sampleFrom generatorReference
              }
      action <- runAt environment target opponent
      finalGenerator <- readIORef generatorReference
      pure (action, finalGenerator)

-- | Run one bot invocation in an existing execution context. Nested
-- simulations reuse the same coin handler, and therefore the same depth-first
-- random stream, while receiving a derived depth value.
runAt :: Env -> Bot -> Bot -> IO Game.Action
runAt environment (HiddenBot chooseAction) opponent = do
  strategy <- evaluate (chooseAction opponent)
  action <- runStrategy environment strategy
  -- Action has no fields, so evaluating it to WHNF evaluates it completely.
  evaluate action

runStrategy :: Env -> StrategyM value -> IO value
runStrategy environment (HiddenM action) = action environment

-- Force both results before updating the runner-owned generator. This keeps
-- invalid probabilities and random-state errors at the coin operation that
-- caused them, as in the former instruction interpreter.
sampleFrom :: IORef Generator -> Rational -> IO Bool
sampleFrom generatorReference probability = do
  generator <- readIORef generatorReference
  (outcome, nextGenerator) <- evaluate (sampleBernoulli probability generator)
  evaluatedOutcome <- evaluate outcome
  evaluatedGenerator <- evaluate nextGenerator
  writeIORef generatorReference evaluatedGenerator
  pure evaluatedOutcome
