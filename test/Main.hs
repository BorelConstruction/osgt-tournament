module Main (main) where

import Control.Exception (SomeException, catch)
import Control.Monad (unless)
import Data.Ratio ((%))
import Game (payoff)
import GameAPI
import Randomness (Generator, sampleBernoulli, seedGenerator)
import Simulation (runBot)

main :: IO ()
main = do
  testPayoffs
  testDepthCutoff
  testCutoffSkipsChild
  testMutualSimulation
  testCounterfactualIsSupplied
  testCallerDepthRestoration
  testSeedReproducibility
  testChildRandomnessIsThreaded
  testLargeRationalProbability
  testEndpointProbabilities
  testInvalidInputs
  testFinalActionIsEvaluated
  putStrLn "All core tests passed."

alwaysCooperate :: Bot
alwaysCooperate = bot (const (finish C))

alwaysDefect :: Bot
alwaysDefect = bot (const (finish D))

copySimulatedOpponent :: Bot
copySimulatedOpponent = bot $ \opponent ->
  simulate opponent copySimulatedOpponent $ \result ->
    case result of
      Nothing -> finish C
      Just action -> finish action

testPayoffs :: IO ()
testPayoffs = do
  assertEqual "C/C payoff" (3, 3) (payoff C C)
  assertEqual "C/D payoff" (0, 5) (payoff C D)
  assertEqual "D/C payoff" (5, 0) (payoff D C)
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

sequentialSimulator :: Bot
sequentialSimulator = bot $ \_ ->
  simulate alwaysCooperate alwaysDefect $ \firstResult ->
    simulate alwaysDefect alwaysCooperate $ \secondResult ->
      if firstResult == Just C && secondResult == Just D
        then finish C
        else finish D

counterfactualProbe :: Bot
counterfactualProbe = bot $ \_ ->
  simulate counterfactualSensitiveTarget alwaysDefect $ \result ->
    finish (if result == Just D then C else D)

counterfactualSensitiveTarget :: Bot
counterfactualSensitiveTarget = bot $ \opponent ->
  simulate opponent alwaysCooperate $ \result ->
    case result of
      Nothing -> finish C
      Just action -> finish action

oneThirdCooperator :: Bot
oneThirdCooperator = bot $ \_ ->
  coin (1 % 3) $ \cooperate ->
    finish (if cooperate then C else D)

simulateCoinThenFlipAgain :: Bot
simulateCoinThenFlipAgain = bot $ \_ ->
  simulate oneThirdCooperator alwaysCooperate $ \_ ->
    coin (1 % 3) $ \cooperate ->
      finish (if cooperate then C else D)

neverCooperate :: Bot
neverCooperate = bot $ \_ ->
  coin 0 $ \cooperate ->
    finish (if cooperate then C else D)

randomlyAlwaysCooperate :: Bot
randomlyAlwaysCooperate = bot $ \_ ->
  coin 1 $ \cooperate ->
    finish (if cooperate then C else D)

invalidCoin :: Bot
invalidCoin = bot $ \_ -> coin (3 % 2) (const (finish C))

negativeCoin :: Bot
negativeCoin = bot $ \_ -> coin ((-1) % 2) (const (finish C))

invalidAction :: Bot
invalidAction = bot $ \_ -> finish (error "invalid final action")

ignoreFailedChild :: Bot
ignoreFailedChild = bot $ \_ ->
  simulate invalidAction alwaysCooperate (const (finish C))

runAction :: Int -> Integer -> Bot -> Bot -> IO Action
runAction depth seed target opponent = do
  (action, _) <- runBot depth (seedGenerator (fromInteger seed)) target opponent
  pure action

runPair :: Int -> Bot -> Bot -> IO (Action, Action)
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
