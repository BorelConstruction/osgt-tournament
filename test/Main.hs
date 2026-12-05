module Main (main) where

import BaselinesTests (runBaselineTests)
import BotRandomness
  ( BotGenerator
  , StopGenerator
  , drawStop
  , sampleBotUniform
  , seedBotGenerator
  , seedStopGenerator
  )
import Control.Exception (SomeException, catch, evaluate, try)
import Control.Monad (forM, forM_, unless)
import Data.Char (toUpper)
import Data.List (nub, unfoldr)
import Data.Ratio ((%))
import Data.Word (Word64)
import DevelopmentSuiteTests (runDevelopmentSuiteTests)
import Game (payoff)
import GameAPI
import Match
  ( FinalRunSetup (..)
  , MatchConfig (..)
  , MatchId (..)
  , MatchResult (..)
  , TournamentSeeds (..)
  , finalRunSetup
  , parseBotMasterSeedHex
  , parseDepthMasterSeedHex
  , renderBotMasterSeedHex
  , renderDepthMasterSeedHex
  , runMatch
  )
import Simulation
  ( BotRunResult (..)
  , SimulateCallLimitExceeded (..)
  , StopDecisions (..)
  , runBot
  )
import TournamentSeeds
  ( BotPosition (BotA, BotB)
  , MatchKey (..)
  , TournamentSeeding (IndependentSeeds, SharedSeeds)
  , botSeedBytes
  , deriveBotSeed
  , deriveStopSeed
  , deriveTournamentBotSeed
  , deriveTournamentStopSeed
  , parseBotSeedHex
  , parseStopSeedHex
  , stopSeedBytes
  )
import TournamentTests (runTournamentTests)
import UniformSampling (sampleBernoulliWith)

main :: IO ()
main = do
  runBaselineTests
  runDevelopmentSuiteTests
  runTournamentTests
  testPayoffs
  testStoppedSimulation
  testStoppedCallSkipsChild
  testMutualSimulation
  testCounterfactualIsSupplied
  testEveryCallTakesItsOwnStop
  testStopDecisionsFollowCallOrder
  testSimulateCallsAreCounted
  testSimulateCallLimit
  testRepeatedSimulationReachesTheLimit
  testSeedCodec
  testSeedDerivation
  testTournamentSeedDerivation
  testChaChaKnownSequence
  testStopKnownSequence
  testUniformBounds
  testUniformRejectionSequence
  testUniformSingletonDoesNotAdvance
  testBernoulliEndpoints
  testBernoulliMultiWordDenominator
  testInvalidBernoulliProbabilities
  testSeedReproducibility
  testSimulatedBotUsesSameRandomGenerator
  testInvalidInputs
  testFinalActionIsEvaluated
  testMatchUsesTopLevelActions
  testMatchStopStreamsFollowIdAndPosition
  testMatchUsesStopProbability
  testMatchReportsSimulateCalls
  testStopsDoNotConsumeBotDraws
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

testStoppedSimulation :: IO ()
testStoppedSimulation = do
  stoppedAction <- runWithStops [True] copySimulatedOpponent alwaysDefect
  simulatedAction <- runWithStops [False] copySimulatedOpponent alwaysDefect
  assertEqual "a stopped simulation returns Nothing" C stoppedAction
  assertEqual "a simulation that runs observes defection" D simulatedAction

testStoppedCallSkipsChild :: IO ()
testStoppedCallSkipsChild = do
  stoppedAction <- runWithStops [True] ignoreFailedChild alwaysCooperate
  assertEqual "a stopped call does not evaluate its child" C stoppedAction
  assertThrows "a call that runs evaluates its child" $ do
    _ <- runWithStops [False] ignoreFailedChild alwaysCooperate
    pure ()

testMutualSimulation :: IO ()
testMutualSimulation =
  forM_ [[True], [False, True], [False, False, False, True]] $ \stops -> do
    action <- runWithStops stops copySimulatedOpponent copySimulatedOpponent
    assertEqual ("mutual simulation with stops " ++ show stops) C action

testCounterfactualIsSupplied :: IO ()
testCounterfactualIsSupplied = do
  nestedStopped <-
    runWithStops [False, True] counterfactualProbe alwaysCooperate
  nestedRan <-
    runWithStops [False, False] counterfactualProbe alwaysCooperate
  assertEqual "a stopped nested simulation leaves the target cooperating" D nestedStopped
  assertEqual
    "simulation target receives the supplied counterfactual"
    C
    nestedRan

-- | The defining difference from a depth drawn once per match: a call that
-- stops does not stop later calls, and each call takes exactly one decision.
testEveryCallTakesItsOwnStop :: IO ()
testEveryCallTakesItsOwnStop = do
  afterStop <- runWithStops [True, False] reportSecondCall alwaysCooperate
  bothStopped <- runWithStops [True, True] reportSecondCall alwaysCooperate
  assertEqual "a call can run after an earlier call stopped" D afterStop
  assertEqual "the second call stops on its own decision" C bothStopped
  result <-
    runBot generousCallLimit (StopDecisions [False, False, True]) zeroBotGenerator sequentialSimulator alwaysCooperate
  assertEqual "two calls that both run" C (botRunAction result)
  assertEqual "each call takes exactly one decision" [True] (remainingStops result)

-- | A simulated bot takes its decisions before its caller continues, so
-- decisions follow the depth-first order in which calls run.
testStopDecisionsFollowCallOrder :: IO ()
testStopDecisionsFollowCallOrder = do
  childStopped <- runWithStops [False, True, False] nestedOrderProbe alwaysCooperate
  callerStopped <- runWithStops [False, False, True] nestedOrderProbe alwaysCooperate
  assertEqual "the child takes the decision after its own call" C childStopped
  assertEqual "the caller's next call waits for the child's decisions" D callerStopped

-- | A run counts every simulate call it makes, at every nesting level, and
-- calls that stop count too.
testSimulateCallsAreCounted :: IO ()
testSimulateCallsAreCounted = do
  noCalls <- countCalls [] alwaysCooperate
  bothRan <- countCalls [False, False] sequentialSimulator
  bothStopped <- countCalls [True, True] sequentialSimulator
  nested <- countCalls [False, True, False] nestedOrderProbe
  assertEqual "a bot that never simulates makes no calls" 0 noCalls
  assertEqual "two calls that run" 2 bothRan
  assertEqual "calls that stop still count" 2 bothStopped
  assertEqual "a simulated bot's calls count toward the run" 3 nested
  where
    countCalls stops target = do
      result <- runBot generousCallLimit (StopDecisions stops) zeroBotGenerator target alwaysCooperate
      pure (botRunSimulateCalls result)

-- | A run may make exactly as many calls as its limit; the next call ends the
-- run before it takes a stop decision.
testSimulateCallLimit :: IO ()
testSimulateCallLimit = do
  atLimit <- runBot 3 (StopDecisions [False, False, False]) zeroBotGenerator threeCalls alwaysCooperate
  assertEqual "a run may use its whole limit" 3 (botRunSimulateCalls atLimit)
  -- Only two decisions are supplied, so a third decision would fail
  -- differently: the limit is checked before the decision is taken.
  overLimit <- tryRun 2 (StopDecisions [False, False]) threeCalls alwaysCooperate
  assertEqual
    "the call after the limit ends the run"
    (Left (SimulateCallLimitExceeded 3))
    overLimit
  -- Nested calls count toward the same limit, so a chain of simulations
  -- that never stops ends there.
  endlessChain <-
    tryRun 10 (StopDecisions (repeat False)) copySimulatedOpponent copySimulatedOpponent
  assertEqual
    "a chain that never stops ends at the limit"
    (Left (SimulateCallLimitExceeded 11))
    endlessChain
  where
    tryRun limit stops target opponent = do
      outcome <- try (runBot limit stops zeroBotGenerator target opponent)
      pure (fmap botRunAction outcome)

-- | The reason for the limit. A bot that simulates its opponent twice per
-- call branches. Against a copy of itself at stop probability 1/5, each call
-- leads to Binomial(2, 4/5) further calls, so the run never ends with
-- probability 15/16, and the limit ends it instead. A bot that simulates once
-- per call forms a single chain, which always ends. Both bots run on the same
-- 32 fixed stop streams.
testRepeatedSimulationReachesTheLimit :: IO ()
testRepeatedSimulationReachesTheLimit = do
  repeatedOutcomes <- mapM (outcomeWith doubleSimulator) streamIndices
  singleOutcomes <- mapM (outcomeWith copySimulatedOpponent) streamIndices
  let reachedLimit = length [() | Left (SimulateCallLimitExceeded _) <- repeatedOutcomes]
  assertTrue
    ( "a bot that simulates twice per call reaches the limit in most runs; it did in "
        ++ show reachedLimit
        ++ " of 32"
    )
    (reachedLimit >= 24)
  assertTrue
    "a bot that simulates once per call never reaches the limit"
    (all isFinished singleOutcomes)
  where
    streamIndices = [0 .. 31]
    callLimit = 10000
    outcomeWith target index = do
      outcome <-
        try
          ( runBot
              callLimit
              (StopDecisions (stopStream (1 % 5) (stopGeneratorFor index)))
              zeroBotGenerator
              target
              target
          )
      pure (fmap botRunSimulateCalls outcome)
    isFinished :: Either SimulateCallLimitExceeded Int -> Bool
    isFinished = either (const False) (const True)
    stopGeneratorFor index =
      seedStopGenerator
        (deriveStopSeed (tournamentDepthMasterSeed tournamentSeeds) (MatchId index) BotA)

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
  assertLeft "short stop seed is rejected" (parseStopSeedHex (take 63 fixtureDepthSeedHex))

-- | Expected values were computed independently with Python's hmac and
-- hashlib modules: HMAC-SHA256 keyed by the master seed over the label
-- followed by the match ID as eight big-endian bytes.
testSeedDerivation :: IO ()
testSeedDerivation = do
  let depthMaster = tournamentDepthMasterSeed tournamentSeeds
      botMaster = tournamentBotMasterSeed tournamentSeeds
      identifier0 = MatchId 0
      identifier1 = MatchId 1
      identifierMax = MatchId (maxBound :: Word64)
      expectedStop label encoded =
        stopSeedBytes (expectRight label (parseStopSeedHex encoded))
      expectedBotA =
        expectRight
          "bot A derivation fixture"
          (parseBotSeedHex "1ec4266cd708e4943b5f654336339ff8c87a0fc3f430fd88de6f2b0bab7dcb31")
      expectedBotB =
        expectRight
          "bot B derivation fixture"
          (parseBotSeedHex "966295b0233d3bb307e5efb77dee0f553765a4bb7be0e95d46010c3f68b957a5")
  assertEqual
    "stop seed derivation for position A in match zero"
    (expectedStop "stop A fixture" "54bacb20a44ddef927979a5d12eef01852b945feb7272605d1fa25e3f9524e55")
    (stopSeedBytes (deriveStopSeed depthMaster identifier0 BotA))
  assertEqual
    "stop seed derivation for position B in match zero"
    (expectedStop "stop B fixture" "1ecb24895ea78df9deb4f3a97a67e00e8dd0e4d7a7ce65841348078762f99745")
    (stopSeedBytes (deriveStopSeed depthMaster identifier0 BotB))
  assertEqual
    "stop seed derivation for match one"
    (expectedStop "stop A match one fixture" "415231c02edda4627219cf1944ea4068b9df68fb4ddb5d8eda1f408caee6cb07")
    (stopSeedBytes (deriveStopSeed depthMaster identifier1 BotA))
  assertEqual
    "stop seed derivation for the maximum match identifier"
    (expectedStop "stop B maximum fixture" "1934ac4898685a1bdf3580f0d62d9a17f73348a3d8ed6fbd5a447a489960176f")
    (stopSeedBytes (deriveStopSeed depthMaster identifierMax BotB))
  assertEqual
    "bot A uses its versioned derivation domain"
    (botSeedBytes expectedBotA)
    (botSeedBytes (deriveBotSeed botMaster identifier0 BotA))
  assertEqual
    "bot B uses its versioned derivation domain"
    (botSeedBytes expectedBotB)
    (botSeedBytes (deriveBotSeed botMaster identifier0 BotB))

-- | Expected values were computed independently with Python's hmac, hashlib,
-- and struct modules from the byte layout that 'deriveTournamentStopSeed'
-- documents: the label, then for independent seeds the two entrant IDs in
-- sorted order with their lengths, the repetition, and the acting side, and
-- for shared seeds the repetition alone.
testTournamentSeedDerivation :: IO ()
testTournamentSeedDerivation = do
  let depthMaster = tournamentDepthMasterSeed tournamentSeeds
      botMaster = tournamentBotMasterSeed tournamentSeeds
      key entrantA entrantB repetition =
        MatchKey
          { matchKeyEntrantA = entrantA
          , matchKeyEntrantB = entrantB
          , matchKeyRepetition = repetition
          }
      stopFor seeding matchKey position =
        stopSeedBytes (deriveTournamentStopSeed seeding depthMaster matchKey position)
      botFor seeding matchKey position =
        botSeedBytes (deriveTournamentBotSeed seeding botMaster matchKey position)
      expectedStop label encoded =
        stopSeedBytes (expectRight label (parseStopSeedHex encoded))
      expectedBot label encoded =
        botSeedBytes (expectRight label (parseBotSeedHex encoded))
      alphaBeta = key "alpha" "beta" 1
      betaAlpha = key "beta" "alpha" 1
  assertEqual
    "independent stop seed of player A"
    (expectedStop "alpha A" "37a93df0dd34c66c27f316de56de86e5281498e10aec5839064fbbb80a448c36")
    (stopFor IndependentSeeds alphaBeta BotA)
  assertEqual
    "independent stop seed of player B"
    (expectedStop "beta B" "00b077a33beddbd4aface0129b4950c70200db135aa2d714312db0e8f21ef6bc")
    (stopFor IndependentSeeds alphaBeta BotB)
  assertEqual
    "listing the entrants the other way round keeps the first entrant's seed"
    (stopFor IndependentSeeds alphaBeta BotA)
    (stopFor IndependentSeeds betaAlpha BotB)
  assertEqual
    "listing the entrants the other way round keeps the second entrant's seed"
    (stopFor IndependentSeeds alphaBeta BotB)
    (stopFor IndependentSeeds betaAlpha BotA)
  assertEqual
    "player A against its own copy"
    (expectedStop "self A" "af92313c298c03723d302b7216db103658b36c6d002cdbc3ad5982a203756e61")
    (stopFor IndependentSeeds (key "alpha" "alpha" 2) BotA)
  assertEqual
    "player B against its own copy"
    (expectedStop "self B" "301549ac7422fc81d26106123d4049f3097e20f0fa0c84ca38d2d12c709a33eb")
    (stopFor IndependentSeeds (key "alpha" "alpha" 2) BotB)
  assertEqual
    "independent bot seed of player A"
    (expectedBot "bot alpha A" "58a3b2eb98b13bc4dc7f37b8d70e512c528196117bf40dac958f266a6ecd4336")
    (botFor IndependentSeeds alphaBeta BotA)
  assertEqual
    "configuration-style IDs, where player A's ID sorts second"
    (expectedStop "long IDs" "08ee7f1e771b7e36fed5ee631fa953efe18790e8c065470ede77bd95518eec19")
    (stopFor IndependentSeeds (key "claude-opus-5-5-001" "baseline-fair" 10) BotA)
  assertEqual
    "shared stop seed of repetition one"
    (expectedStop "shared stop" "993f1f477b654ef18434cdfb69d315c4436a9ef4fe07a8cfba220336e0c4b7fb")
    (stopFor SharedSeeds alphaBeta BotA)
  assertEqual
    "shared bot seed of repetition one"
    (expectedBot "shared bot" "76eb00cca2d94aef89f092cc288b544a2062bf51b6ad66975c970de6d872974e")
    (botFor SharedSeeds alphaBeta BotB)
  assertEqual
    "shared stop seed of repetition two"
    (expectedStop "shared stop two" "4e0003f5dd87051b30050c32199a4dd4168ff56f093cb670f8d6b1e03599ca64")
    (stopFor SharedSeeds (key "x" "y" 2) BotB)
  assertTrue
    "shared seeds ignore the pair and the position"
    ( all
        (== stopFor SharedSeeds alphaBeta BotA)
        [ stopFor SharedSeeds (key entrantA entrantB 1) position
        | (entrantA, entrantB) <- [("alpha", "beta"), ("beta", "alpha"), ("gamma", "gamma"), ("x", "y")]
        , position <- [BotA, BotB]
        ]
    )
  assertTrue
    "independent seeds differ between repetitions"
    (stopFor IndependentSeeds alphaBeta BotA /= stopFor IndependentSeeds (key "alpha" "beta" 2) BotA)
  assertTrue
    "a tournament match never reuses a numbered match's seed"
    (stopFor IndependentSeeds alphaBeta BotA /= stopSeedBytes (deriveStopSeed depthMaster (MatchId 1) BotA))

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

-- | Stop draws use the same keystream as bot draws. With the zero key, the
-- words above are all accepted, so a draw at probability 1/d stops exactly
-- when its word is divisible by d. Only a word's last decimal digit decides
-- that for d = 5 and d = 2.
testStopKnownSequence :: IO ()
testStopKnownSequence = do
  assertEqual
    "zero-key stop draws at probability 1/5"
    [True, False, False, True, False, False, True, False]
    (take 8 (stopStream (1 % 5) zeroStopGenerator))
  assertEqual
    "zero-key stop draws at probability 1/2"
    [True, True, True, False, False, False, True, True]
    (take 8 (stopStream (1 % 2) zeroStopGenerator))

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

-- | 'countingWord' returns 0, 1, 2, ... and its state counts the words used.
testBernoulliEndpoints :: IO ()
testBernoulliEndpoints = do
  assertEqual
    "probability one is true without using a word"
    (True, 0)
    (sampleBernoulliWith countingWord 1 0)
  assertEqual
    "probability zero is false without using a word"
    (False, 0)
    (sampleBernoulliWith countingWord 0 0)
  assertEqual
    "a draw at probability 1/5 compares one word's remainder with the numerator"
    [(True, 1), (False, 2)]
    [sampleBernoulliWith countingWord (1 % 5) 0, sampleBernoulliWith countingWord (1 % 5) 1]

testBernoulliMultiWordDenominator :: IO ()
testBernoulliMultiWordDenominator =
  assertEqual
    "a denominator above 2^64 uses the multi-word sampler"
    2
    (snd (sampleBernoulliWith countingWord (1 % 18446744073709551617) 0))

testInvalidBernoulliProbabilities :: IO ()
testInvalidBernoulliProbabilities =
  forM_ [(-1) % 2, 3 % 2] $ \probability ->
    assertThrows ("Bernoulli probability " ++ show probability ++ " is rejected") $ do
      _ <- evaluate (fst (sampleBernoulliWith countingWord probability 0))
      pure ()

testSeedReproducibility :: IO ()
testSeedReproducibility = do
  let initialGenerator = botGeneratorFor (MatchId 42) BotA
  first <- runBot generousCallLimit noStops initialGenerator oneThirdCooperator alwaysDefect
  second <-
    runBot generousCallLimit noStops (botGeneratorFor (MatchId 42) BotA) oneThirdCooperator alwaysDefect
  assertEqual
    "same seed reproduces the bot action"
    (botRunAction first)
    (botRunAction second)
  assertEqual
    "same seed reproduces the following stream position"
    (nextBotWord (botRunFinalGenerator first))
    (nextBotWord (botRunFinalGenerator second))
  unless (nextBotWord initialGenerator /= nextBotWord (botRunFinalGenerator first)) $
    ioError (userError "a nontrivial uniform draw did not advance the generator")

testSimulatedBotUsesSameRandomGenerator :: IO ()
testSimulatedBotUsesSameRandomGenerator = do
  let initialGenerator = botGeneratorFor (MatchId 42) BotA
      (_, afterFirstDraw) = sampleBotUniform 3 initialGenerator
      (_, expectedGenerator) = sampleBotUniform 3 afterFirstDraw
  result <-
    runBot generousCallLimit (StopDecisions [False]) initialGenerator simulateUniformThenDrawAgain alwaysCooperate
  assertEqual
    "a simulated bot uses random values before its caller continues"
    (nextBotWord expectedGenerator)
    (nextBotWord (botRunFinalGenerator result))

testInvalidInputs :: IO ()
testInvalidInputs = do
  forM_ [0, (-1) % 2, 3 % 2] $ \probability ->
    assertThrows ("stop probability " ++ show probability ++ " is rejected") $ do
      _ <-
        runMatch
          tournamentSeeds
          matchConfig {matchSimulationDepthStopProbability = probability}
          alwaysCooperate
          alwaysDefect
      pure ()
  forM_ [0, -1] $ \limit ->
    assertThrows ("simulate-call limit " ++ show limit ++ " is rejected") $ do
      _ <-
        runMatch
          tournamentSeeds
          matchConfig {matchSimulateCallLimit = limit}
          alwaysCooperate
          alwaysDefect
      pure ()
  assertThrows "zero uniform upper bound is rejected" $ do
    _ <- runBot generousCallLimit noStops zeroBotGenerator zeroBoundBot alwaysDefect
    pure ()
  assertThrows "negative uniform upper bound is rejected" $ do
    _ <- runBot generousCallLimit noStops zeroBotGenerator negativeBoundBot alwaysDefect
    pure ()

testFinalActionIsEvaluated :: IO ()
testFinalActionIsEvaluated =
  assertThrows "a failed final action is not returned as success" $ do
    _ <- runBot generousCallLimit noStops zeroBotGenerator invalidAction alwaysDefect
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

-- | Each final bot run takes its decisions from the stop stream of its own
-- match and position. 'firstStopReporter' reveals its run's first decision.
testMatchStopStreamsFollowIdAndPosition :: IO ()
testMatchStopStreamsFollowIdAndPosition = do
  outcomes <-
    forM [1 .. 20] $ \identifier -> do
      let config = matchConfig {matchId = MatchId identifier}
          expected position =
            if firstStop (finalRunSetup tournamentSeeds config position) then C else D
      result <- runMatch tournamentSeeds config firstStopReporter firstStopReporter
      assertEqual
        ("match " ++ show identifier ++ " uses each position's own stop stream")
        (expected BotA, expected BotB)
        (matchActionA result, matchActionB result)
      pure (matchActionA result, matchActionB result)
  assertTrue
    "the two positions of a match stop independently"
    (any (uncurry (/=)) outcomes)
  assertTrue
    "the first decision differs between matches"
    (length (nub (map fst outcomes)) > 1)
  where
    firstStop setup =
      case stopStream (setupStopProbability setup) (seedStopGenerator (setupStopSeed setup)) of
        decision : _ -> decision
        [] -> error "a stop stream is infinite"

testMatchUsesStopProbability :: IO ()
testMatchUsesStopProbability = do
  result <-
    runMatch
      tournamentSeeds
      matchConfig {matchSimulationDepthStopProbability = 1}
      firstStopReporter
      firstStopReporter
  assertEqual
    "with stop probability one every simulate call stops"
    (C, C)
    (matchActionA result, matchActionB result)

testMatchReportsSimulateCalls :: IO ()
testMatchReportsSimulateCalls = do
  result <- runMatch tournamentSeeds matchConfig simulateThenCooperate alwaysDefect
  assertEqual
    "a match reports each run's simulate calls"
    (1, 0)
    (matchSimulateCallsA result, matchSimulateCallsB result)
  assertThrows "runMatch reports a run over its simulate-call limit" $ do
    _ <- runMatch tournamentSeeds matchConfig {matchSimulateCallLimit = 1} sequentialSimulator alwaysCooperate
    pure ()

testStopsDoNotConsumeBotDraws :: IO ()
testStopsDoNotConsumeBotDraws = do
  let expectedA = expectedHalfAction (matchId matchConfig) BotA
      expectedB = expectedHalfAction (matchId matchConfig) BotB
  result <- runMatch tournamentSeeds matchConfig simulateThenHalf simulateThenHalf
  assertEqual
    "stop decisions do not consume either bot's random stream"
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
    , matchSimulateCallLimit = 1000
    }

-- | A limit no test bot reaches unless the test means it to.
generousCallLimit :: Int
generousCallLimit = 1000000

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

threeCalls :: Bot
threeCalls = bot $ \_ -> do
  _ <- simulate alwaysCooperate alwaysCooperate
  _ <- simulate alwaysCooperate alwaysCooperate
  _ <- simulate alwaysCooperate alwaysCooperate
  pure C

-- | Simulate the opponent twice against this bot, then defect.
doubleSimulator :: Bot
doubleSimulator = bot $ \opponent -> do
  _ <- simulate opponent doubleSimulator
  _ <- simulate opponent doubleSimulator
  pure D

-- | Ignore the first call's result and report whether the second ran.
reportSecondCall :: Bot
reportSecondCall = bot $ \_ -> do
  _ <- simulate alwaysCooperate alwaysCooperate
  secondResult <- simulate alwaysDefect alwaysCooperate
  pure (if secondResult == Just D then D else C)

-- | Cooperate exactly when this bot's first simulate call stops.
firstStopReporter :: Bot
firstStopReporter = bot $ \_ -> do
  result <- simulate alwaysCooperate alwaysCooperate
  pure (if result == Nothing then C else D)

-- | Simulate 'firstStopReporter', then make a second call. The result is C
-- only when the reporter's call stops and both of this bot's calls run.
nestedOrderProbe :: Bot
nestedOrderProbe = bot $ \_ -> do
  reported <- simulate firstStopReporter alwaysCooperate
  second <- simulate alwaysCooperate alwaysCooperate
  pure (if reported == Just C && second == Just C then C else D)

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

oneThirdCooperator :: Bot
oneThirdCooperator = bot $ \_ -> do
  choice <- uniform 3
  pure (if choice == 0 then C else D)

simulateThenHalf :: Bot
simulateThenHalf = bot $ \_ -> do
  _ <- simulate alwaysCooperate alwaysCooperate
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

-- | Run a bot with scripted stop decisions and a fixed bot generator.
runWithStops :: [Bool] -> Bot -> Bot -> IO Action
runWithStops stops target opponent = do
  result <-
    runBot
      generousCallLimit
      (StopDecisions stops)
      (botGeneratorFor (MatchId 10) BotA)
      target
      opponent
  pure (botRunAction result)

noStops :: StopDecisions
noStops = StopDecisions []

remainingStops :: BotRunResult -> [Bool]
remainingStops result =
  case botRunRemainingStops result of
    StopDecisions stops -> stops

stopStream :: Rational -> StopGenerator -> [Bool]
stopStream probability = unfoldr (Just . drawStop probability)

countingWord :: Word64 -> (Word64, Word64)
countingWord state = (state, state + 1)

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

zeroStopGenerator :: StopGenerator
zeroStopGenerator =
  seedStopGenerator
    ( expectRight
        "zero stop seed fixture"
        (parseStopSeedHex (replicate 64 '0'))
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
