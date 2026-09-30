module Main (main) where

import Control.Exception (SomeException, catch, evaluate)
import Control.Monad (unless)
import Data.Ratio ((%))
import Game (payoff)
import GameAPI
import Match
  ( MatchConfig (..)
  , MatchResult (..)
  , runMatch
  )
import Randomness (Generator, sampleBernoulli, sampleGeometric, seedGenerator)
import Simulation (runBot)

main :: IO ()
main = do
  testPayoffs
  testDepthCutoff
  testCutoffSkipsChild
  testMutualSimulation
  testCounterfactualIsSupplied
  testCallerDepthRestoration
  testCapturedOperationUsesCurrentDepth
  testSeedReproducibility
  testChildRandomnessIsThreaded
  testLargeRationalProbability
  testEndpointProbabilities
  testGeometricEndpoint
  testGeometricKnownSample
  testInvalidGeometricParameters
  testInvalidInputs
  testFinalActionIsEvaluated
  testMatchUsesTopLevelActions
  testMatchSamplesOneSharedDepth
  testMatchRecordsSampledDepth
  testMatchUsesDepthConfiguration
  testMatchDepthRandomnessIsIndependent
  testMatchReproducibility
  testMatchPropagatesFailures
  putStrLn "All core tests passed."

alwaysCooperate :: Bot
alwaysCooperate = bot (const (pure C))

alwaysDefect :: Bot
alwaysDefect = bot (const (pure D))

copySimulatedOpponent :: Bot
copySimulatedOpponent = bot $ \opponent -> do
  result <- simulate opponent copySimulatedOpponent
  case result of
    Nothing -> pure C
    Just action -> pure action

testPayoffs :: IO ()
testPayoffs = do
  assertEqual "C/C payoff" (2, 2) (payoff C C)
  assertEqual "C/D payoff" (0, 3) (payoff C D)
  assertEqual "D/C payoff" (3, 0) (payoff D C)
  assertEqual "D/D payoff" (1, 1) (payoff D D)

testDepthCutoff :: IO ()
testDepthCutoff = do
  cutoffAction <- runAction 0 1 copySimulatedOpponent alwaysDefect
  simulatedAction <- runAction 1 1 copySimulatedOpponent alwaysDefect
  deeperAction <- runAction 4 1 copySimulatedOpponent alwaysDefect
  assertEqual "depth-zero simulation returns Nothing" C cutoffAction
  assertEqual "positive-depth simulation observes defection" D simulatedAction
  assertEqual "deeper simulation observes defection" D deeperAction

testCutoffSkipsChild :: IO ()
testCutoffSkipsChild = do
  cutoffAction <- runAction 0 1 ignoreFailedChild alwaysCooperate
  assertEqual "depth-zero cutoff does not evaluate its child" C cutoffAction
  assertThrows "positive depth evaluates a requested child" $ do
    _ <- runAction 1 1 ignoreFailedChild alwaysCooperate
    pure ()

testMutualSimulation :: IO ()
testMutualSimulation = do
  atZero <- runPair 0 copySimulatedOpponent copySimulatedOpponent
  atOne <- runPair 1 copySimulatedOpponent copySimulatedOpponent
  atFour <- runPair 4 copySimulatedOpponent copySimulatedOpponent
  assertEqual "mutual simulation at depth zero" (C, C) atZero
  assertEqual "mutual simulation above zero" (C, C) atOne
  assertEqual "deeper mutual simulation" (C, C) atFour

testCounterfactualIsSupplied :: IO ()
testCounterfactualIsSupplied = do
  beforeNestedRequest <- runAction 1 2 counterfactualProbe alwaysCooperate
  afterNestedRequest <- runAction 2 2 counterfactualProbe alwaysCooperate
  assertEqual "nested request reaches its cutoff" D beforeNestedRequest
  assertEqual "simulation target receives the supplied counterfactual" C afterNestedRequest

testCallerDepthRestoration :: IO ()
testCallerDepthRestoration = do
  atZero <- runAction 0 2 sequentialSimulator alwaysCooperate
  atOne <- runAction 1 2 sequentialSimulator alwaysCooperate
  assertEqual "sequential simulations are both cut off at depth zero" D atZero
  assertEqual "caller depth is restored after a child" C atOne

testCapturedOperationUsesCurrentDepth :: IO ()
testCapturedOperationUsesCurrentDepth = do
  action <- runAction 2 3 contextCaptureProbe runsCounterfactual
  assertEqual
    "a captured operation uses the nested bot's current depth"
    C
    action

testSeedReproducibility :: IO ()
testSeedReproducibility = do
  let initialGenerator = seedGenerator 42
  first <- runBot 0 (seedGenerator 42) oneThirdCooperator alwaysDefect
  second <- runBot 0 (seedGenerator 42) oneThirdCooperator alwaysDefect
  assertEqual "same seed reproduces action and generator" first second
  unless (snd first /= initialGenerator) $
    ioError (userError "a nontrivial Bernoulli draw did not advance the generator")
  assertEqual
    "fixed seed has a stable rational Bernoulli sequence"
    [False, False, True, True, False, True, False, False, False, False, False, False]
    (sampleSequence 12 (1 % 3) (seedGenerator 42))

testChildRandomnessIsThreaded :: IO ()
testChildRandomnessIsThreaded = do
  let initialGenerator = seedGenerator 42
      (_, afterFirstDraw) = sampleBernoulli (1 % 3) initialGenerator
      (_, expectedGenerator) = sampleBernoulli (1 % 3) afterFirstDraw
  (_, actualGenerator) <-
    runBot 1 initialGenerator simulateCoinThenFlipAgain alwaysCooperate
  assertEqual
    "child randomness is threaded into the caller continuation"
    expectedGenerator
    actualGenerator

testLargeRationalProbability :: IO ()
testLargeRationalProbability = do
  let initialGenerator = seedGenerator 42
      largeDenominator = 18446744073709551617
      (result, afterLargeDraw) =
        sampleBernoulli (1 % largeDenominator) initialGenerator
      (_, afterFirstWord) = sampleBernoulli (1 % 3) initialGenerator
      (_, afterSecondWord) = sampleBernoulli (1 % 3) afterFirstWord
  assertEqual "large-denominator draw is reproducible" False result
  assertEqual
    "large denominator uses the multi-word sampler"
    afterSecondWord
    afterLargeDraw

testEndpointProbabilities :: IO ()
testEndpointProbabilities = do
  let initialGenerator = seedGenerator 99
  neverResult <- runBot 0 initialGenerator neverCooperate alwaysDefect
  alwaysResult <- runBot 0 initialGenerator randomlyAlwaysCooperate alwaysDefect
  assertEqual "probability zero is exact and does not advance state" (D, initialGenerator) neverResult
  assertEqual "probability one is exact and does not advance state" (C, initialGenerator) alwaysResult

testGeometricEndpoint :: IO ()
testGeometricEndpoint = do
  let initialGenerator = seedGenerator 99
  assertEqual
    "geometric stop probability one produces depth zero without advancing state"
    (0, initialGenerator)
    (sampleGeometric 1 initialGenerator)

testGeometricKnownSample :: IO ()
testGeometricKnownSample = do
  let initialGenerator = seedGenerator 42
      (_, afterFirstFailure) = sampleBernoulli (1 % 3) initialGenerator
      (_, afterSecondFailure) = sampleBernoulli (1 % 3) afterFirstFailure
      (_, afterSuccess) = sampleBernoulli (1 % 3) afterSecondFailure
  assertEqual
    "geometric sampling counts failures and returns the generator after success"
    (2, afterSuccess)
    (sampleGeometric (1 % 3) initialGenerator)

testInvalidGeometricParameters :: IO ()
testInvalidGeometricParameters = do
  assertGeometricThrows "zero geometric stop probability is rejected" 0
  assertGeometricThrows "negative geometric stop probability is rejected" ((-1) % 2)
  assertGeometricThrows "geometric stop probability above one is rejected" (3 % 2)
  where
    assertGeometricThrows label probability =
      assertThrows label $ do
        _ <- evaluate (fst (sampleGeometric probability (seedGenerator 0)))
        pure ()

testInvalidInputs :: IO ()
testInvalidInputs = do
  assertThrows "negative simulation depth is rejected" $ do
    _ <- runBot (-1) (seedGenerator 0) alwaysCooperate alwaysDefect
    pure ()
  assertThrows "invalid Bernoulli probability is rejected" $ do
    _ <- runBot 0 (seedGenerator 0) invalidCoin alwaysDefect
    pure ()
  assertThrows "negative Bernoulli probability is rejected" $ do
    _ <- runBot 0 (seedGenerator 0) negativeCoin alwaysDefect
    pure ()

testFinalActionIsEvaluated :: IO ()
testFinalActionIsEvaluated =
  assertThrows "a failed final action is not returned as success" $ do
    _ <- runBot 0 (seedGenerator 0) invalidAction alwaysDefect
    pure ()

testMatchUsesTopLevelActions :: IO ()
testMatchUsesTopLevelActions = do
  result <- runMatch matchConfig simulateThenCooperate alwaysDefect
  assertEqual
    "match returns both top-level actions"
    (C, D)
    (matchActionA result, matchActionB result)
  assertEqual
    "match calculates payoffs from only the top-level actions"
    (0, 3)
    (matchPayoffA result, matchPayoffB result)

testMatchSamplesOneSharedDepth :: IO ()
testMatchSamplesOneSharedDepth = do
  result <- runMatch matchConfig counterfactualProbe counterfactualProbe
  assertEqual
    "both top-level executions use the match's single sampled depth"
    (C, C)
    (matchActionA result, matchActionB result)

testMatchRecordsSampledDepth :: IO ()
testMatchRecordsSampledDepth = do
  result <- runMatch matchConfig alwaysCooperate alwaysDefect
  assertEqual
    "match records its sampled simulation depth"
    2
    (matchSampledSimulationDepth result)

testMatchUsesDepthConfiguration :: IO ()
testMatchUsesDepthConfiguration = do
  stoppedImmediately <-
    runMatch
      matchConfig {matchSimulationDepthStopProbability = 1}
      alwaysCooperate
      alwaysDefect
  differentSeed <-
    runMatch
      matchConfig {matchSimulationDepthSeed = 0}
      alwaysCooperate
      alwaysDefect
  assertEqual
    "match uses its configured depth stop probability"
    0
    (matchSampledSimulationDepth stoppedImmediately)
  assertEqual
    "match uses its configured depth seed"
    1
    (matchSampledSimulationDepth differentSeed)

testMatchDepthRandomnessIsIndependent :: IO ()
testMatchDepthRandomnessIsIndependent = do
  let botGenerator = seedGenerator 7
      (expectedCoin, _) = sampleBernoulli (1 % 2) botGenerator
      (_, generatorAfterCoupledDepthSample) =
        sampleGeometric (1 % 3) botGenerator
      (coinAfterCoupledDepthSample, _) =
        sampleBernoulli (1 % 2) generatorAfterCoupledDepthSample
      expectedAction = if expectedCoin then C else D
      independentConfig = matchConfig {matchSeedA = 7, matchSeedB = 7}
  unless (expectedCoin /= coinAfterCoupledDepthSample) $
    ioError (userError "depth-randomness independence fixture does not distinguish the streams")
  result <- runMatch independentConfig halfCooperator halfCooperator
  assertEqual
    "depth sampling does not consume either bot's random stream"
    (expectedAction, expectedAction)
    (matchActionA result, matchActionB result)

testMatchReproducibility :: IO ()
testMatchReproducibility = do
  first <- runMatch matchConfig simulateCoinThenFlipAgain oneThirdCooperator
  second <- runMatch matchConfig simulateCoinThenFlipAgain oneThirdCooperator
  assertEqual "the same match configuration reproduces the complete result" first second

testMatchPropagatesFailures :: IO ()
testMatchPropagatesFailures = do
  assertThrows "a failure from bot A propagates from the match" $ do
    _ <- runMatch matchConfig invalidAction alwaysCooperate
    pure ()
  assertThrows "a failure from bot B propagates from the match" $ do
    _ <- runMatch matchConfig alwaysCooperate invalidAction
    pure ()

matchConfig :: MatchConfig
matchConfig =
  MatchConfig
    { matchSimulationDepthStopProbability = 1 % 3
    , matchSimulationDepthSeed = 42
    , matchSeedA = 20260926
    , matchSeedB = 20260927
    }

sequentialSimulator :: Bot
sequentialSimulator = bot $ \_ -> do
  firstResult <- simulate alwaysCooperate alwaysDefect
  secondResult <- simulate alwaysDefect alwaysCooperate
  if firstResult == Just C && secondResult == Just D
    then pure C
    else pure D

counterfactualProbe :: Bot
counterfactualProbe = bot $ \_ -> do
  result <- simulate counterfactualSensitiveTarget alwaysDefect
  pure (if result == Just D then C else D)

counterfactualSensitiveTarget :: Bot
counterfactualSensitiveTarget = bot $ \opponent -> do
  result <- simulate opponent alwaysCooperate
  case result of
    Nothing -> pure C
    Just action -> pure action

contextCaptureProbe :: Bot
contextCaptureProbe = bot $ \opponent -> do
  let capturedOperation :: StrategyM (Maybe Action)
      capturedOperation = simulate alwaysDefect alwaysCooperate
      counterfactual = bot $ \_ -> do
        nestedResult <- capturedOperation
        pure $ case nestedResult of
          Nothing -> C
          Just _ -> D
  observed <- simulate opponent counterfactual
  pure (if observed == Just C then C else D)

runsCounterfactual :: Bot
runsCounterfactual = bot $ \counterfactual -> do
  observed <- simulate counterfactual alwaysCooperate
  case observed of
    Nothing -> pure D
    Just action -> pure action

oneThirdCooperator :: Bot
oneThirdCooperator = bot $ \_ -> do
  cooperate <- coin (1 % 3)
  pure (if cooperate then C else D)

halfCooperator :: Bot
halfCooperator = bot $ \_ -> do
  cooperate <- coin (1 % 2)
  pure (if cooperate then C else D)

simulateCoinThenFlipAgain :: Bot
simulateCoinThenFlipAgain = bot $ \_ -> do
  _ <- simulate oneThirdCooperator alwaysCooperate
  cooperate <- coin (1 % 3)
  pure (if cooperate then C else D)

neverCooperate :: Bot
neverCooperate = bot $ \_ -> do
  cooperate <- coin 0
  pure (if cooperate then C else D)

randomlyAlwaysCooperate :: Bot
randomlyAlwaysCooperate = bot $ \_ -> do
  cooperate <- coin 1
  pure (if cooperate then C else D)

invalidCoin :: Bot
invalidCoin = bot $ \_ -> do
  _ <- coin (3 % 2)
  pure C

negativeCoin :: Bot
negativeCoin = bot $ \_ -> do
  _ <- coin ((-1) % 2)
  pure C

invalidAction :: Bot
invalidAction = bot $ \_ -> pure (error "invalid final action")

ignoreFailedChild :: Bot
ignoreFailedChild = bot $ \_ -> do
  _ <- simulate invalidAction alwaysCooperate
  pure C

simulateThenCooperate :: Bot
simulateThenCooperate = bot $ \_ -> do
  _ <- simulate alwaysDefect alwaysCooperate
  pure C

runAction :: Integer -> Integer -> Bot -> Bot -> IO Action
runAction depth seed target opponent = do
  (action, _) <- runBot depth (seedGenerator (fromInteger seed)) target opponent
  pure action

runPair :: Integer -> Bot -> Bot -> IO (Action, Action)
runPair depth leftBot rightBot = do
  leftAction <- runAction depth 10 leftBot rightBot
  rightAction <- runAction depth 11 rightBot leftBot
  pure (leftAction, rightAction)

sampleSequence :: Int -> Rational -> Generator -> [Bool]
sampleSequence count probability generator
  | count <= 0 = []
  | otherwise =
      case sampleBernoulli probability generator of
        (result, nextGenerator) ->
          result : sampleSequence (count - 1) probability nextGenerator

assertEqual :: (Eq value, Show value) => String -> value -> value -> IO ()
assertEqual label expected actual =
  unless (expected == actual) $
    ioError . userError $
      label ++ ": expected " ++ show expected ++ ", got " ++ show actual

assertThrows :: String -> IO () -> IO ()
assertThrows label action = do
  threw <- (action >> pure False) `catch` handleException
  unless threw (ioError (userError (label ++ ": expected an exception")))
  where
    handleException :: SomeException -> IO Bool
    handleException _ = pure True
