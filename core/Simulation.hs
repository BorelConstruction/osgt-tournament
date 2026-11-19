{-# LANGUAGE Trustworthy #-}

module Simulation
  ( simulate
  , StopDecisions (..)
  , SimulateCallLimitExceeded (..)
  , BotRunResult (..)
  , runBot
  ) where

import Control.Exception (Exception, evaluate, throwIO)
import BotRandomness (BotGenerator, sampleBotUniform)
import Control.Monad (when)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import qualified Game
import Strategy
  ( Bot (..)
  , Env (..)
  , StrategyM (..)
  )

-- | Simulate a target against a supplied counterfactual opponent. Every call
-- counts toward the run's limit on simulate calls and then takes the run's
-- next stop decision. A stopped call returns 'Nothing' without running the
-- target. Otherwise the target runs, and its own simulate calls count and
-- take later decisions in the same run.
--
-- Each call decides independently, so a call that stops does not stop the
-- next one. A bot that simulates several times per call therefore branches,
-- and when the branching repeats inside the simulations, the number of
-- simulations can grow without bound. The limit on simulate calls ends such a
-- run.
simulate :: Bot -> Bot -> StrategyM (Maybe Game.Action)
simulate target counterfactual =
  HiddenM $ \environment -> do
    stops <- beginSimulateCall environment
    if stops
      then pure Nothing
      else Just <$> runAt environment target counterfactual

-- | The stop decisions of one final bot run, in the order of its simulate
-- calls; 'True' stops a call. A real run receives an infinite list drawn from
-- its secret stop seed, so the list must never be logged, and the type has no
-- 'Show' instance for that reason. Tests supply finite lists; a run that needs
-- more decisions than such a list holds fails.
newtype StopDecisions = StopDecisions [Bool]

-- | Ends a final bot run that starts more simulate calls than its limit
-- allows. It holds the number of calls the run had started, including the one
-- that ended it. Only the runner can catch it: catching an exception needs
-- 'IO', which strategies cannot reach, and this module is private to the
-- runner.
newtype SimulateCallLimitExceeded = SimulateCallLimitExceeded Int
  deriving (Eq, Show)

instance Exception SimulateCallLimitExceeded

-- | A bot run's action and simulate-call count, together with what remains of
-- the run's two random streams. Tests use the remaining streams to check how
-- many values a run consumed.
data BotRunResult = BotRunResult
  { botRunAction :: !Game.Action
  , -- | The run's simulate calls at every nesting level, including calls
    -- that stopped.
    botRunSimulateCalls :: !Int
  , botRunRemainingStops :: StopDecisions
  , botRunFinalGenerator :: BotGenerator
  }

-- | Run a bot against an opponent with the given limit on simulate calls,
-- stop decisions, and starting random generator. The run may make at most
-- @callLimit@ simulate calls; the next call throws 'SimulateCallLimitExceeded'
-- before it takes a stop decision. If bot code throws an exception, 'runBot'
-- does not catch it.
runBot
  :: Int
  -> StopDecisions
  -> BotGenerator
  -> Bot
  -> Bot
  -> IO BotRunResult
runBot callLimit stops generator target opponent = do
  callCountReference <- newIORef 0
  stopsReference <- newIORef stops
  generatorReference <- newIORef generator
  let environment =
        Env
          { runUniformOperation = sampleFrom generatorReference
          , beginSimulateCall =
              beginCall callLimit callCountReference stopsReference
          }
  action <- runAt environment target opponent
  simulateCalls <- readIORef callCountReference
  remainingStops <- readIORef stopsReference
  finalGenerator <- readIORef generatorReference
  pure
    BotRunResult
      { botRunAction = action
      , botRunSimulateCalls = simulateCalls
      , botRunRemainingStops = remainingStops
      , botRunFinalGenerator = finalGenerator
      }

-- | Run one bot call. A nested simulation shares its caller's environment, so
-- it consumes random values and stop decisions before the caller continues.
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

-- Count one simulate call, end the run if the count goes over the limit, and
-- otherwise take the call's stop decision. Checking the count first means the
-- call that ends the run takes no decision.
beginCall :: Int -> IORef Int -> IORef StopDecisions -> IO Bool
beginCall callLimit callCountReference stopsReference = do
  previousCalls <- readIORef callCountReference
  let calls = previousCalls + 1
  writeIORef callCountReference $! calls
  when (calls > callLimit) $
    throwIO (SimulateCallLimitExceeded calls)
  takeStop stopsReference

-- Take the run's next stop decision. Evaluate it before saving the rest of the
-- list, so an error occurs at the call that caused it.
takeStop :: IORef StopDecisions -> IO Bool
takeStop stopsReference = do
  StopDecisions decisions <- readIORef stopsReference
  case decisions of
    [] -> throwIO (userError "the run needed more stop decisions than it was given")
    decision : remaining -> do
      evaluatedDecision <- evaluate decision
      writeIORef stopsReference (StopDecisions remaining)
      pure evaluatedDecision
