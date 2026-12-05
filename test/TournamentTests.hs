module TournamentTests (runTournamentTests) where

import Control.Monad (forM, forM_, unless)
import Data.Ratio ((%))
import Data.Word (Word64)
import GameAPI
import Match
  ( BotPosition (BotA, BotB)
  , FinalRunResult (..)
  , MatchConfig (..)
  , MatchId (..)
  , MatchKey (..)
  , MatchResult (..)
  , TournamentMatchConfig (..)
  , TournamentSeeding (IndependentSeeds, SharedSeeds)
  , TournamentSeeds (..)
  , finalRunSetup
  , parseBotMasterSeedHex
  , parseDepthMasterSeedHex
  , runFinalBot
  , runMatch
  , runMatchWith
  , tournamentRunSetup
  )
import Tournament
  ( CompletedMatch (..)
  , PlannedMatch (..)
  , RunFailure (..)
  , RunOutcome (..)
  , StrategySummary (..)
  , identicalPlayGroups
  , planRoundRobin
  , planTournament
  , scoredAction
  , scoredPayoffs
  , summarizeStrategies
  )

runTournamentTests :: IO ()
runTournamentTests = do
  testRoundRobinWithSelfPlay
  testRoundRobinWithoutSelfPlay
  testTournamentWithBaselines
  testFailedRunsScoreAsDefection
  testStrategySummaries
  testFinalBotRunsReproduceRunMatch
  testTournamentRunSetups
  testIdenticalPlayGroups

testRoundRobinWithSelfPlay :: IO ()
testRoundRobinWithSelfPlay = do
  let plan = planRoundRobin 3 2 True
  assertEqual "self-play match IDs" [1 .. 12] (map matchNumber plan)
  assertEqual
    "self-play pairs in configuration order"
    [ (0, 0), (0, 0), (0, 1), (0, 1), (0, 2), (0, 2)
    , (1, 1), (1, 1), (1, 2), (1, 2), (2, 2), (2, 2)
    ]
    (map pairOf plan)
  assertEqual
    "self-play repetitions"
    (concat (replicate 6 [1, 2]))
    (map plannedRepetition plan)

testRoundRobinWithoutSelfPlay :: IO ()
testRoundRobinWithoutSelfPlay = do
  let plan = planRoundRobin 3 2 False
  assertEqual "match IDs without self-play" [1 .. 6] (map matchNumber plan)
  assertEqual
    "pairs without self-play"
    [(0, 1), (0, 1), (0, 2), (0, 2), (1, 2), (1, 2)]
    (map pairOf plan)
  assertEqual "a single strategy has no opponent" [] (planRoundRobin 1 3 False)

-- | Baselines enter after the strategies, and the strategies' own matches
-- come first with the IDs they would have without baselines.
testTournamentWithBaselines :: IO ()
testTournamentWithBaselines = do
  forM_ [(count, repetitions, selfPlay) | count <- [1, 2, 3], repetitions <- [1, 2], selfPlay <- [False, True]] $
    \(count, repetitions, selfPlay) ->
      assertEqual
        ("no baselines gives the plain round-robin for " ++ show (count, repetitions, selfPlay))
        (planRoundRobin count repetitions selfPlay)
        (planTournament count 0 repetitions selfPlay)
  let plan = planTournament 3 1 1 False
  assertEqual "match IDs with a baseline" [1 .. 6] (map matchNumber plan)
  assertEqual
    "the strategies' pairs first, then the pairs with the baseline"
    [(0, 1), (0, 2), (1, 2), (0, 3), (1, 3), (2, 3)]
    (map pairOf plan)
  assertEqual
    "the strategies' matches keep their IDs"
    (planRoundRobin 3 1 False)
    (take 3 plan)
  let withSelfPlay = planTournament 2 2 2 True
  assertEqual
    "self-play applies to baselines too"
    ( concatMap
        (replicate 2)
        [(0, 0), (0, 1), (1, 1), (0, 2), (0, 3), (1, 2), (1, 3), (2, 2), (2, 3), (3, 3)]
    )
    (map pairOf withSelfPlay)
  assertEqual
    "repetitions with baselines"
    (concat (replicate 10 [1, 2]))
    (map plannedRepetition withSelfPlay)
  assertEqual
    "one strategy plays the baselines, which also play each other"
    [(0, 1), (0, 2), (1, 2)]
    (map pairOf (planTournament 1 2 1 False))

testFailedRunsScoreAsDefection :: IO ()
testFailedRunsScoreAsDefection = do
  assertEqual "a completed run keeps its action" C (scoredAction (RunCompleted C))
  forM_ failures $ \failure ->
    assertEqual ("failed run " ++ show failure) D (scoredAction (RunFailed failure))
  assertEqual
    "a failed run against a cooperator scores like defection"
    (3, 0)
    (scoredPayoffs (completed 1 0 1 (RunFailed RunTimedOut) (RunCompleted C)))
  where
    failures =
      [ RunRaisedException "message"
      , RunExceededSimulateCalls
      , RunExceededMemory
      , RunTimedOut
      , RunCrashed (-9) "killed"
      ]

testStrategySummaries :: IO ()
testStrategySummaries = do
  let matches =
        [ completed 1 0 1 (RunCompleted C) (RunFailed RunTimedOut)
        , completed 2 0 0 (RunCompleted C) (RunCompleted D)
        , completed 3 1 1 (RunFailed (RunRaisedException "boom")) (RunFailed (RunCrashed 1 ""))
        , completed 4 0 1 (RunFailed RunExceededSimulateCalls) (RunCompleted C)
        , completed 5 1 0 (RunFailed RunExceededMemory) (RunCompleted D)
        ]
  case summarizeStrategies 3 matches of
    [first, second, unused] -> do
      assertEqual
        "strategy 0 summary"
        StrategySummary
          { summaryMatches = 4
          , summaryRuns = 5
          , summaryTotalPayoff = 11 % 2
          , summaryCooperatedRuns = 2
          , summaryDefectedRuns = 2
          , summaryErrorRuns = 0
          , summarySimulationLimitRuns = 1
          , summaryMemoryLimitRuns = 0
          , summaryTimeoutRuns = 0
          , summaryCrashedRuns = 0
          }
        first
      assertEqual
        "strategy 1 summary"
        StrategySummary
          { summaryMatches = 4
          , summaryRuns = 5
          , summaryTotalPayoff = 5
          , summaryCooperatedRuns = 1
          , summaryDefectedRuns = 0
          , summaryErrorRuns = 1
          , summarySimulationLimitRuns = 0
          , summaryMemoryLimitRuns = 1
          , summaryTimeoutRuns = 1
          , summaryCrashedRuns = 1
          }
        second
      assertEqual "a strategy without matches" 0 (summaryMatches unused)
    summaries ->
      ioError (userError ("expected three summaries, got " ++ show (length summaries)))

-- | The tournament performs each final bot run in its own process through
-- 'runFinalBot'; together the two runs must reproduce 'runMatch' exactly.
testFinalBotRunsReproduceRunMatch :: IO ()
testFinalBotRunsReproduceRunMatch =
  forM_ [1 .. 20] $ \identifier ->
    forM_ botPairs $ \(label, botA, botB) -> do
      let config =
            MatchConfig
              { matchId = MatchId identifier
              , matchSimulationDepthStopProbability = 1 % 3
              , matchSimulateCallLimit = 1000
              }
      expected <- runMatch seeds config botA botB
      resultA <- runFinalBot (finalRunSetup seeds config BotA) botA botB
      resultB <- runFinalBot (finalRunSetup seeds config BotB) botB botA
      assertEqual
        (label ++ " match " ++ show identifier)
        ( matchActionA expected
        , matchActionB expected
        , matchSimulateCallsA expected
        , matchSimulateCallsB expected
        )
        ( finalRunAction resultA
        , finalRunAction resultB
        , finalRunSimulateCalls resultA
        , finalRunSimulateCalls resultB
        )
  where
    botPairs =
      [ ("random mirror against coin", randomMirror, coin)
      , ("random mirror against itself", randomMirror, randomMirror)
      ]

-- | Under both seeding rules, a tournament match played through
-- 'runMatchWith' equals its two runs played separately, and listing the
-- entrants the other way round only swaps the positions. With shared seeds,
-- two copies of a bot under different IDs play identically against the same
-- opponent; with independent seeds they do not.
testTournamentRunSetups :: IO ()
testTournamentRunSetups = do
  forM_ [IndependentSeeds, SharedSeeds] $ \seeding ->
    forM_ [1 .. 20] $ \repetition -> do
      let setups entrantA entrantB =
            tournamentRunSetup seeds (tournamentConfig seeding entrantA entrantB repetition)
          label = show seeding ++ " repetition " ++ show repetition
      expected <- runMatchWith (setups "mirror" "coin") randomMirror coin
      resultA <- runFinalBot (setups "mirror" "coin" BotA) randomMirror coin
      resultB <- runFinalBot (setups "mirror" "coin" BotB) coin randomMirror
      assertEqual
        (label ++ ": separate runs")
        (matchActionA expected, matchActionB expected, matchSimulateCallsA expected, matchSimulateCallsB expected)
        (finalRunAction resultA, finalRunAction resultB, finalRunSimulateCalls resultA, finalRunSimulateCalls resultB)
      mirrored <- runMatchWith (setups "coin" "mirror") coin randomMirror
      assertEqual
        (label ++ ": entrants listed the other way round")
        (matchActionA expected, matchActionB expected, matchSimulateCallsA expected, matchSimulateCallsB expected)
        (matchActionB mirrored, matchActionA mirrored, matchSimulateCallsB mirrored, matchSimulateCallsA mirrored)
  copies <-
    forM [IndependentSeeds, SharedSeeds] $ \seeding ->
      mapM
        ( \repetition -> do
            first <-
              runMatchWith
                (tournamentRunSetup seeds (tournamentConfig seeding "mirror-1" "coin" repetition))
                randomMirror
                coin
            second <-
              runMatchWith
                (tournamentRunSetup seeds (tournamentConfig seeding "mirror-2" "coin" repetition))
                randomMirror
                coin
            pure (first == second)
        )
        [1 .. 20]
  case copies of
    [independentCopies, sharedCopies] -> do
      assertEqual "with shared seeds, copies play identically" True (and sharedCopies)
      assertEqual "with independent seeds, copies draw their own values" False (and independentCopies)
    _ -> ioError (userError "expected one result per seeding rule")

-- | Entrants that every opponent saw play alike, and that played alike
-- against each other and against their own copies, form a group.
testIdenticalPlayGroups :: IO ()
testIdenticalPlayGroups = do
  let twins =
        [ played 0 1 1 (completedWith C 3) (completedWith C 3)
        , played 0 2 1 (completedWith C 5) (completedWith D 1)
        , played 1 2 1 (completedWith C 5) (completedWith D 1)
        ]
  assertEqual "two entrants that played alike" [[0, 1]] (identicalPlayGroups 3 twins)
  assertEqual
    "an opponent that saw them differently"
    []
    (identicalPlayGroups 3 (replaceAt 2 (played 1 2 1 (completedWith C 5) (completedWith D 2)) twins))
  assertEqual
    "different runs against each other"
    []
    (identicalPlayGroups 3 (replaceAt 0 (played 0 1 1 (completedWith C 3) (completedWith D 3)) twins))
  assertEqual
    "a difference in a later repetition"
    []
    ( identicalPlayGroups
        3
        ( twins
            ++ [ played 0 1 2 (completedWith C 1) (completedWith C 1)
               , played 0 2 2 (completedWith D 0) (completedWith C 1)
               , played 1 2 2 (completedWith C 0) (completedWith C 1)
               ]
        )
    )
  assertEqual
    "exception text, which names the package unit, is not compared"
    [[0, 1]]
    ( identicalPlayGroups
        3
        [ played 0 1 1 (completedWith C 3) (completedWith C 3)
        , played 0 2 1 (raised "osgt-submission-s0: boom") (completedWith D 1)
        , played 1 2 1 (raised "osgt-submission-s1: boom") (completedWith D 1)
        ]
    )
  assertEqual
    "self-play runs are compared too"
    [[0, 1]]
    (identicalPlayGroups 2 selfPlay)
  assertEqual
    "different self-play runs"
    []
    (identicalPlayGroups 2 (replaceAt 2 (played 1 1 1 (completedWith C 2) (completedWith C 3)) selfPlay))
  assertEqual
    "groups in order of their first members"
    [[0, 2], [1, 4]]
    (identicalPlayGroups 5 (fromBehaviours [7, 8, 7, 9, 8]))
  assertEqual
    "three entrants that played alike"
    [[1, 2, 3]]
    (identicalPlayGroups 4 (fromBehaviours [5, 6, 6, 6]))
  assertEqual "no two alike" [] (identicalPlayGroups 3 (fromBehaviours [1, 2, 3]))
  where
    selfPlay =
      [ played 0 0 1 (completedWith C 2) (completedWith C 2)
      , played 0 1 1 (completedWith D 1) (completedWith D 1)
      , played 1 1 1 (completedWith C 2) (completedWith C 2)
      ]
    completedWith action calls = (RunCompleted action, Just calls)
    raised message = (RunFailed (RunRaisedException message), Nothing)
    replaceAt index value items = take index items ++ value : drop (index + 1) items
    -- Every pair of entrants plays once; a run depends only on the acting
    -- entrant's and the opponent's behaviours, so entrants with the same
    -- behaviour play alike.
    fromBehaviours behaviours =
      [ played
          entrantA
          entrantB
          1
          (runOf (behaviours !! entrantA) (behaviours !! entrantB))
          (runOf (behaviours !! entrantB) (behaviours !! entrantA))
      | entrantA <- [0 .. length behaviours - 1]
      , entrantB <- [entrantA + 1 .. length behaviours - 1]
      ]
    runOf acting opponent =
      completedWith (if acting == opponent then C else D) (10 * acting + opponent)

played
  :: Int
  -> Int
  -> Int
  -> (RunOutcome, Maybe Int)
  -> (RunOutcome, Maybe Int)
  -> (CompletedMatch, Maybe Int, Maybe Int)
played strategyA strategyB repetition (outcomeA, callsA) (outcomeB, callsB) =
  ( CompletedMatch
      { completedPlan =
          PlannedMatch
            { plannedMatchId = MatchId 1
            , plannedRepetition = repetition
            , plannedStrategyA = strategyA
            , plannedStrategyB = strategyB
            }
      , completedOutcomeA = outcomeA
      , completedOutcomeB = outcomeB
      }
  , callsA
  , callsB
  )

tournamentConfig :: TournamentSeeding -> String -> String -> Int -> TournamentMatchConfig
tournamentConfig seeding entrantA entrantB repetition =
  TournamentMatchConfig
    { tournamentMatchKey =
        MatchKey
          { matchKeyEntrantA = entrantA
          , matchKeyEntrantB = entrantB
          , matchKeyRepetition = repetition
          }
    , tournamentMatchSeeding = seeding
    , tournamentMatchStopProbability = 1 % 3
    , tournamentMatchSimulateCallLimit = 1000
    }

randomMirror :: Bot
randomMirror = bot $ \opponent -> do
  draw <- uniform 3
  if draw == 0
    then pure D
    else do
      observed <- simulate opponent randomMirror
      pure (maybe C id observed)

coin :: Bot
coin = bot $ \_ -> do
  draw <- uniform 2
  pure (if draw == 0 then C else D)

completed :: Word64 -> Int -> Int -> RunOutcome -> RunOutcome -> CompletedMatch
completed identifier strategyA strategyB outcomeA outcomeB =
  CompletedMatch
    { completedPlan =
        PlannedMatch
          { plannedMatchId = MatchId identifier
          , plannedRepetition = 1
          , plannedStrategyA = strategyA
          , plannedStrategyB = strategyB
          }
    , completedOutcomeA = outcomeA
    , completedOutcomeB = outcomeB
    }

seeds :: TournamentSeeds
seeds =
  TournamentSeeds
    { tournamentDepthMasterSeed =
        expectRight (parseDepthMasterSeedHex (concat (replicate 32 "3c")))
    , tournamentBotMasterSeed =
        expectRight (parseBotMasterSeedHex (concat (replicate 32 "c3")))
    }
  where
    expectRight (Right value) = value
    expectRight (Left message) = error ("invalid test seed: " ++ message)

matchNumber :: PlannedMatch -> Word64
matchNumber planned =
  case plannedMatchId planned of
    MatchId identifier -> identifier

pairOf :: PlannedMatch -> (Int, Int)
pairOf planned = (plannedStrategyA planned, plannedStrategyB planned)

assertEqual :: (Eq value, Show value) => String -> value -> value -> IO ()
assertEqual label expected actual =
  unless (expected == actual) $
    ioError . userError $
      label ++ ": expected " ++ show expected ++ ", got " ++ show actual
