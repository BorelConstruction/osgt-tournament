{-# LANGUAGE Trustworthy #-}

module Simulation
  ( simulate
  , runBot
  ) where

import Control.Exception (evaluate, throwIO)
import BotRandomness (BotGenerator, sampleBotUniform)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import qualified Game
import Strategy
  ( Bot (..)
  , Env (..)
  , StrategyM (..)
  )

-- | Simulate a target against a supplied counterfactual opponent. 
-- Note that the
-- operation needs an environment to it run.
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

-- | Run a bot against an opponent with the given maximum simulation depth and
-- starting random generator. If bot code throws an exception, 'runBot' does
-- not catch it.
runBot
  :: Integer
  -> BotGenerator
  -> Bot
  -> Bot
  -> IO (Game.Action, BotGenerator)
runBot maximumDepth generator target opponent
  | maximumDepth < 0 = throwIO (userError "simulation depth must be non-negative")
  | otherwise = do
      generatorReference <- newIORef generator
      let environment =
            Env
              { remainingSimulationDepth = maximumDepth
              , runUniformOperation = sampleFrom generatorReference
              }
      action <- runAt environment target opponent
      finalGenerator <- readIORef generatorReference
      pure (action, finalGenerator)

-- | Run one bot call. A nested simulation uses the same random generator as its
-- caller, so it consumes its random values before the caller continues. A
-- nested simulation may simulate one level less than its caller.
runAt :: Env -> Bot -> Bot -> IO Game.Action
runAt environment (HiddenBot chooseAction) opponent = do
  strategy <- evaluate (chooseAction opponent)
  action <- runStrategy environment strategy
  -- Action has no fields, so evaluating it to WHNF evaluates it completely.
  evaluate action

runStrategy :: Env -> StrategyM value -> IO value
runStrategy environment (HiddenM action) = action environment

-- Read the current generator, make one random choice, and save the updated
-- generator. Evaluate both results before saving them so an error occurs at
-- the call that caused it.

sampleFrom :: IORef BotGenerator -> Integer -> IO Integer
sampleFrom generatorReference upperBound = do
  generator <- readIORef generatorReference
  (outcome, nextGenerator) <-
    evaluate (sampleBotUniform upperBound generator)
  evaluatedOutcome <- evaluate outcome
  evaluatedGenerator <- evaluate nextGenerator
  writeIORef generatorReference evaluatedGenerator
  pure evaluatedOutcome
