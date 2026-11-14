module Main (main) where

import BaselinesTests (runBaselineTests)
import BotRandomness
  ( BotGenerator
  , sampleBotUniform
  , seedBotGenerator
  )
import Control.Exception (SomeException, catch, evaluate)
import Control.Monad (unless)
import Data.Char (toUpper)
import Data.Ratio ((%))
import Data.Word (Word64)
import DevelopmentSuiteTests (runDevelopmentSuiteTests)
import Game (payoff)
import GameAPI
import Match
  ( MatchConfig (..)
  , MatchId (..)
  , MatchResult (..)
  , TournamentSeeds (..)
  , parseBotMasterSeedHex
  , parseDepthMasterSeedHex
  , renderBotMasterSeedHex
  , renderDepthMasterSeedHex
  , runMatch
  )
import Randomness
  ( sampleBernoulli
  , sampleGeometric
  , seedDepthGenerator
  )
import Simulation (runBot)
import TournamentSeeds
  ( BotPosition (BotA, BotB)
  , botSeedBytes
  , deriveBotSeed
  , deriveDepthSeed
  , parseBotSeedHex
  )
import TournamentTests (runTournamentTests)

main :: IO ()
main = do
  runBaselineTests
  runDevelopmentSuiteTests
  runTournamentTests
  testPayoffs
  testDepthCutoff
  testCutoffSkipsChild
  testMutualSimulation
  testCounterfactualIsSupplied
  testCallerDepthRestoration
  testCapturedOperationUsesCurrentDepth
  testSeedCodec
  testSeedDerivation
  testChaChaKnownSequence
  testUniformBounds
  testUniformRejectionSequence
  testUniformSingletonDoesNotAdvance
  testSeedReproducibility
  testSimulatedBotUsesSameRandomGenerator
  testLargeDepthProbability
  testGeometricEndpoint
  testGeometricKnownSample
  testInvalidGeometricParameters
  testInvalidInputs
  testFinalActionIsEvaluated
  testMatchUsesTopLevelActions
  testMatchSamplesOneSharedDepth
  testMatchRecordsDepth
  testMatchUsesDepthConfiguration
  testMatchDepthRandomnessIsIndependent
  testMatchReproducibility
  testMatchReportsBotFailures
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
  cutoffAction <- runAction 0 1 BotA copySimulatedOpponent alwaysDefect
  simulatedAction <- runAction 1 1 BotA copySimulatedOpponent alwaysDefect
  deeperAction <- runAction 4 1 BotA copySimulatedOpponent alwaysDefect
  assertEqual "depth-zero simulation returns Nothing" C cutoffAction
  assertEqual "positive-depth simulation observes defection" D simulatedAction
  assertEqual "deeper simulation observes defection" D deeperAction

testCutoffSkipsChild :: IO ()
testCutoffSkipsChild = do
  cutoffAction <- runAction 0 1 BotA ignoreFailedChild alwaysCooperate
  assertEqual "depth-zero cutoff does not evaluate its child" C cutoffAction
  assertThrows "positive depth evaluates a requested child" $ do
    _ <- runAction 1 1 BotA ignoreFailedChild alwaysCooperate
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
  beforeNestedRequest <-
    runAction 1 2 BotA counterfactualProbe alwaysCooperate
  afterNestedRequest <-
    runAction 2 2 BotA counterfactualProbe alwaysCooperate
  assertEqual "nested request reaches its cutoff" D beforeNestedRequest
  assertEqual
    "simulation target receives the supplied counterfactual"
    C
    afterNestedRequest

testCallerDepthRestoration :: IO ()
testCallerDepthRestoration = do
  atZero <- runAction 0 2 BotA sequentialSimulator alwaysCooperate
  atOne <- runAction 1 2 BotA sequentialSimulator alwaysCooperate
  assertEqual "sequential simulations are both cut off at depth zero" D atZero
  assertEqual "caller depth is restored after a child" C atOne

testCapturedOperationUsesCurrentDepth :: IO ()
testCapturedOperationUsesCurrentDepth = do
  action <- runAction 2 3 BotA contextCaptureProbe runsCounterfactual
  assertEqual
    "a captured operation uses the nested bot's current depth"
    C
    action

testSeedCodec :: IO ()
testSeedCodec = do
  let depthSeed =
        expectRight
          "valid depth seed fixture"
          (parseDepthMasterSeedHex fixtureDepthSeedHex)
      botSeed =
        expectRight
          "valid bot seed fixture"
          (parseBotMasterSeedHex fixtureBotSeedHex)
      upperDepthHex = map toUpper fixtureDepthSeedHex
      upperBotHex = map toUpper fixtureBotSeedHex
  assertEqual
    "depth seed rendering uses lowercase hexadecimal"
    fixtureDepthSeedHex
    (renderDepthMasterSeedHex depthSeed)
  assertEqual
    "bot seed rendering uses lowercase hexadecimal"
    fixtureBotSeedHex
    (renderBotMasterSeedHex botSeed)
  assertEqual
    "uppercase depth seed input renders in lowercase"
    fixtureDepthSeedHex
    (renderDepthMasterSeedHex (expectRight "uppercase depth seed" (parseDepthMasterSeedHex upperDepthHex)))
  assertEqual
    "uppercase bot seed input renders in lowercase"
    fixtureBotSeedHex
    (renderBotMasterSeedHex (expectRight "uppercase bot seed" (parseBotMasterSeedHex upperBotHex)))
  assertLeft "empty depth seed is rejected" (parseDepthMasterSeedHex "")
  assertLeft
    "short bot seed is rejected"
    (parseBotMasterSeedHex (take 63 fixtureBotSeedHex))
  assertLeft
    "long bot seed is rejected"
    (parseBotMasterSeedHex (fixtureBotSeedHex ++ "0"))
  assertLeft
    "non-hexadecimal seed is rejected"
    (parseDepthMasterSeedHex ('g' : drop 1 fixtureDepthSeedHex))
  assertLeft
    "seed whitespace is rejected"
    (parseBotMasterSeedHex (' ' : drop 1 fixtureBotSeedHex))
  assertLeft
    "0x-prefixed seed is rejected"
    (parseDepthMasterSeedHex ("0x" ++ drop 2 fixtureDepthSeedHex))

testSeedDerivation :: IO ()
testSeedDerivation = do
  let depthMaster = tournamentDepthMasterSeed tournamentSeeds
      botMaster = tournamentBotMasterSeed tournamentSeeds
      identifier0 = MatchId 0
      identifier1 = MatchId 1
      identifierMax = MatchId (maxBound :: Word64)
      expectedBotA =
        expectRight
          "bot A derivation fixture"
          (parseBotSeedHex "1ec4266cd708e4943b5f654336339ff8c87a0fc3f430fd88de6f2b0bab7dcb31")
      expectedBotB =
        expectRight
          "bot B derivation fixture"
          (parseBotSeedHex "966295b0233d3bb307e5efb77dee0f553765a4bb7be0e95d46010c3f68b957a5")
  assertEqual
    "depth seed derivation for match zero"
    14842706520885900249
    (deriveDepthSeed depthMaster identifier0)
  assertEqual
    "depth seed derivation for match one"
    14473825698854523792
    (deriveDepthSeed depthMaster identifier1)
  assertEqual
    "depth seed derivation for maximum match identifier"
    16722779413778666503
    (deriveDepthSeed depthMaster identifierMax)
  assertEqual
    "bot A uses its versioned derivation domain"
    (botSeedBytes expectedBotA)
    (botSeedBytes (deriveBotSeed botMaster identifier0 BotA))
  assertEqual
    "bot B uses its versioned derivation domain"
    (botSeedBytes expectedBotB)
    (botSeedBytes (deriveBotSeed botMaster identifier0 BotB))

testChaChaKnownSequence :: IO ()
testChaChaKnownSequence =
  assertEqual
    "ChaCha20 zero-key stream uses 20 rounds, counter zero, and big-endian words"
    [ 8554834528524385680
    , 4637980724442873128
    , 13678023299035950362
    , 12121139108906470855
    , 15726949764229974157
    , 8585233353963751991
    , 7657167149925441820
    , 14089430524341675398
    ]
    (sampleBotSequence 8 wordBase zeroBotGenerator)

testUniformBounds :: IO ()
testUniformBounds =
  mapM_ assertInRange [1, 2, 3, wordBase, wordBase + 1, 2 ^ (130 :: Int) + 123]
  where
    assertInRange upperBound = do
      let (value, _) = sampleBotUniform upperBound zeroBotGenerator
      unless (value >= 0 && value < upperBound) $
        ioError . userError $
          "uniform result outside [0, " ++ show upperBound ++ ")"

testUniformRejectionSequence :: IO ()
testUniformRejectionSequence = do
  let (_, afterFirstWord) = sampleBotUniform wordBase zeroBotGenerator
      (_, afterSecondWord) = sampleBotUniform wordBase afterFirstWord
      rejectionBound = 9223372036854775809
      (accepted, afterRejections) =
        sampleBotUniform rejectionBound afterSecondWord
      (nextWord, _) = sampleBotUniform wordBase afterRejections
  assertEqual
    "uniform sampling rejects incomplete-space candidates"
    8585233353963751991
    accepted
  assertEqual
    "rejected words advance the hidden stream"
    7657167149925441820
    nextWord

testUniformSingletonDoesNotAdvance :: IO ()
testUniformSingletonDoesNotAdvance = do
  let (singleton, afterSingleton) = sampleBotUniform 1 zeroBotGenerator
      (expectedNext, _) = sampleBotUniform wordBase zeroBotGenerator
      (actualNext, _) = sampleBotUniform wordBase afterSingleton
  assertEqual "uniform 1 returns the only possible value" 0 singleton
  assertEqual
    "uniform 1 does not advance the bot stream"
    expectedNext
    actualNext

testSeedReproducibility :: IO ()
testSeedReproducibility = do
  let initialGenerator = botGeneratorFor (MatchId 42) BotA
  (firstAction, firstFinalGenerator) <-
    runBot 0 initialGenerator oneThirdCooperator alwaysDefect
  (secondAction, secondFinalGenerator) <-
    runBot 0 (botGeneratorFor (MatchId 42) BotA) oneThirdCooperator alwaysDefect
  assertEqual "same seed reproduces the bot action" firstAction secondAction
  assertEqual
    "same seed reproduces the following stream position"
    (nextBotWord firstFinalGenerator)
    (nextBotWord secondFinalGenerator)
  unless (nextBotWord initialGenerator /= nextBotWord firstFinalGenerator) $
    ioError (userError "a nontrivial uniform draw did not advance the generator")

testSimulatedBotUsesSameRandomGenerator :: IO ()
testSimulatedBotUsesSameRandomGenerator = do
  let initialGenerator = botGeneratorFor (MatchId 42) BotA
      (_, afterFirstDraw) = sampleBotUniform 3 initialGenerator
      (_, expectedGenerator) = sampleBotUniform 3 afterFirstDraw
  (_, actualGenerator) <-
    runBot 1 initialGenerator simulateUniformThenDrawAgain alwaysCooperate
  assertEqual
    "a simulated bot uses random values before its caller continues"
    (nextBotWord expectedGenerator)
    (nextBotWord actualGenerator)

testLargeDepthProbability :: IO ()
testLargeDepthProbability = do
  let initialGenerator = seedDepthGenerator 42
      largeDenominator = 18446744073709551617
      (result, afterLargeDraw) =
        sampleBernoulli (1 % largeDenominator) initialGenerator
      (_, afterFirstWord) = sampleBernoulli (1 % 3) initialGenerator
      (_, afterSecondWord) = sampleBernoulli (1 % 3) afterFirstWord
  assertEqual "large depth-probability draw is reproducible" False result
  assertTrue
    "large depth-probability denominator uses the multi-word sampler"
    (afterSecondWord == afterLargeDraw)

testGeometricEndpoint :: IO ()
testGeometricEndpoint = do
  let initialGenerator = seedDepthGenerator 99
  assertTrue
    "geometric stop probability one produces depth zero without advancing state"
    (sampleGeometric 1 initialGenerator == (0, initialGenerator))

testGeometricKnownSample :: IO ()
testGeometricKnownSample = do
  let initialGenerator = seedDepthGenerator 42
      (_, afterFirstFailure) = sampleBernoulli (1 % 3) initialGenerator
      (_, afterSecondFailure) = sampleBernoulli (1 % 3) afterFirstFailure
      (_, afterSuccess) = sampleBernoulli (1 % 3) afterSecondFailure
  assertTrue
    "geometric sampling counts failures and returns the generator after success"
    (sampleGeometric (1 % 3) initialGenerator == (2, afterSuccess))

testInvalidGeometricParameters :: IO ()
testInvalidGeometricParameters = do
  assertGeometricThrows "zero geometric stop probability is rejected" 0
  assertGeometricThrows "negative geometric stop probability is rejected" ((-1) % 2)
  assertGeometricThrows "geometric stop probability above one is rejected" (3 % 2)
  where
    assertGeometricThrows label probability =
      assertThrows label $ do
        _ <- evaluate (fst (sampleGeometric probability (seedDepthGenerator 0)))
        pure ()

testInvalidInputs :: IO ()
testInvalidInputs = do
  assertThrows "negative simulation depth is rejected" $ do
    _ <- runBot (-1) zeroBotGenerator alwaysCooperate alwaysDefect
    pure ()
  assertThrows "zero uniform upper bound is rejected" $ do
    _ <- runBot 0 zeroBotGenerator zeroBoundBot alwaysDefect
    pure ()
  assertThrows "negative uniform upper bound is rejected" $ do
    _ <- runBot 0 zeroBotGenerator negativeBoundBot alwaysDefect
    pure ()

testFinalActionIsEvaluated :: IO ()
testFinalActionIsEvaluated =
  assertThrows "a failed final action is not returned as success" $ do
    _ <- runBot 0 zeroBotGenerator invalidAction alwaysDefect
    pure ()

testMatchUsesTopLevelActions :: IO ()
testMatchUsesTopLevelActions = do
  result <-
    runMatch tournamentSeeds matchConfig simulateThenCooperate alwaysDefect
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
  result <-
    runMatch tournamentSeeds matchConfig counterfactualProbe counterfactualProbe
  assertEqual
    "both final bot runs use the match's single sampled depth"
    (matchActionA result)
    (matchActionB result)

testMatchRecordsDepth :: IO ()
testMatchRecordsDepth = do
  result <- runMatch tournamentSeeds matchConfig alwaysCooperate alwaysDefect
  let expectedDepth = expectedDepthFor matchConfig
  assertEqual
    "match records its sampled simulation depth"
    expectedDepth
    (matchSampledSimulationDepth result)

testMatchUsesDepthConfiguration :: IO ()
testMatchUsesDepthConfiguration = do
  let immediateConfig =
        matchConfig {matchSimulationDepthStopProbability = 1}
      nextMatchConfig = matchConfig {matchId = MatchId 2}
  stoppedImmediately <-
    runMatch tournamentSeeds immediateConfig alwaysCooperate alwaysDefect
  nextMatch <-
    runMatch tournamentSeeds nextMatchConfig alwaysCooperate alwaysDefect
  assertEqual
    "match uses its configured depth stop probability"
    0
    (matchSampledSimulationDepth stoppedImmediately)
  assertEqual
    "match uses its ID to calculate the depth seed"
    (expectedDepthFor nextMatchConfig)
    (matchSampledSimulationDepth nextMatch)

testMatchDepthRandomnessIsIndependent :: IO ()
testMatchDepthRandomnessIsIndependent = do
  let expectedA = expectedHalfAction (matchId matchConfig) BotA
      expectedB = expectedHalfAction (matchId matchConfig) BotB
  result <- runMatch tournamentSeeds matchConfig halfCooperator halfCooperator
  assertEqual
    "depth sampling does not consume either bot's random stream"
    (expectedA, expectedB)
    (matchActionA result, matchActionB result)

testMatchReproducibility :: IO ()
testMatchReproducibility = do
  first <-
    runMatch tournamentSeeds matchConfig simulateUniformThenDrawAgain oneThirdCooperator
  second <-
    runMatch tournamentSeeds matchConfig simulateUniformThenDrawAgain oneThirdCooperator
  assertEqual
    "the same masters and match configuration reproduce the complete result"
    first
    second

testMatchReportsBotFailures :: IO ()
testMatchReportsBotFailures = do
  assertThrows "runMatch reports a failure thrown by bot A" $ do
    _ <- runMatch tournamentSeeds matchConfig invalidAction alwaysCooperate
    pure ()
  assertThrows "runMatch reports a failure thrown by bot B" $ do
    _ <- runMatch tournamentSeeds matchConfig alwaysCooperate invalidAction
    pure ()

tournamentSeeds :: TournamentSeeds
tournamentSeeds =
  TournamentSeeds
    { tournamentDepthMasterSeed =
        expectRight
          "depth master seed fixture"
          (parseDepthMasterSeedHex fixtureDepthSeedHex)
    , tournamentBotMasterSeed =
        expectRight
          "bot master seed fixture"
          (parseBotMasterSeedHex fixtureBotSeedHex)
    }

fixtureDepthSeedHex :: String
fixtureDepthSeedHex =
  "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"

fixtureBotSeedHex :: String
fixtureBotSeedHex =
  "202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f"

matchConfig :: MatchConfig
matchConfig =
  MatchConfig
    { matchId = MatchId 1
    , matchSimulationDepthStopProbability = 1 % 3
    }

expectedDepthFor :: MatchConfig -> Integer
expectedDepthFor config =
  fst
    ( sampleGeometric
        (matchSimulationDepthStopProbability config)
        ( seedDepthGenerator
            ( deriveDepthSeed
                (tournamentDepthMasterSeed tournamentSeeds)
                (matchId config)
            )
        )
    )

expectedHalfAction :: MatchId -> BotPosition -> Action
expectedHalfAction identifier position =
  let (choice, _) = sampleBotUniform 2 (botGeneratorFor identifier position)
   in if choice == 0 then C else D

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
  choice <- uniform 3
  pure (if choice == 0 then C else D)

halfCooperator :: Bot
halfCooperator = bot $ \_ -> do
  choice <- uniform 2
  pure (if choice == 0 then C else D)

simulateUniformThenDrawAgain :: Bot
simulateUniformThenDrawAgain = bot $ \_ -> do
  _ <- simulate oneThirdCooperator alwaysCooperate
  choice <- uniform 3
  pure (if choice == 0 then C else D)

zeroBoundBot :: Bot
zeroBoundBot = bot $ \_ -> do
  _ <- uniform 0
  pure C

negativeBoundBot :: Bot
negativeBoundBot = bot $ \_ -> do
  _ <- uniform (-1)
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

runAction
  :: Integer
  -> Word64
  -> BotPosition
  -> Bot
  -> Bot
  -> IO Action
runAction depth identifier position target opponent = do
  (action, _) <-
    runBot
      depth
      (botGeneratorFor (MatchId identifier) position)
      target
      opponent
  pure action

runPair :: Integer -> Bot -> Bot -> IO (Action, Action)
runPair depth leftBot rightBot = do
  leftAction <- runAction depth 10 BotA leftBot rightBot
  rightAction <- runAction depth 10 BotB rightBot leftBot
  pure (leftAction, rightAction)

botGeneratorFor :: MatchId -> BotPosition -> BotGenerator
botGeneratorFor identifier position =
  seedBotGenerator
    ( deriveBotSeed
        (tournamentBotMasterSeed tournamentSeeds)
        identifier
        position
    )

zeroBotGenerator :: BotGenerator
zeroBotGenerator =
  seedBotGenerator
    ( expectRight
        "zero bot seed fixture"
        (parseBotSeedHex (replicate 64 '0'))
    )

nextBotWord :: BotGenerator -> Integer
nextBotWord = fst . sampleBotUniform wordBase

sampleBotSequence :: Int -> Integer -> BotGenerator -> [Integer]
sampleBotSequence count upperBound generator
  | count <= 0 = []
  | otherwise =
      case sampleBotUniform upperBound generator of
        (result, nextGenerator) ->
          result : sampleBotSequence (count - 1) upperBound nextGenerator

wordBase :: Integer
wordBase = 18446744073709551616

expectRight :: String -> Either String value -> value
expectRight label result =
  case result of
    Left message -> error (label ++ ": " ++ message)
    Right value -> value

assertLeft :: String -> Either error value -> IO ()
assertLeft label result =
  case result of
    Left _ -> pure ()
    Right _ -> ioError (userError (label ++ ": expected Left"))

assertEqual :: (Eq value, Show value) => String -> value -> value -> IO ()
assertEqual label expected actual =
  unless (expected == actual) $
    ioError . userError $
      label ++ ": expected " ++ show expected ++ ", got " ++ show actual

assertTrue :: String -> Bool -> IO ()
assertTrue label condition =
  unless condition (ioError (userError (label ++ ": assertion failed")))

assertThrows :: String -> IO () -> IO ()
assertThrows label action = do
  threw <- (action >> pure False) `catch` handleException
  unless threw (ioError (userError (label ++ ": expected an exception")))
  where
    handleException :: SomeException -> IO Bool
    handleException _ = pure True
