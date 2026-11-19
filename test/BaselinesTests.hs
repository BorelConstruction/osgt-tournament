module BaselinesTests (runBaselineTests) where

import Baselines
  ( Baseline (..)
  , BaselineName (..)
  , baselineNameText
  , baselines
  , budgetBurnerBot
  , coinTossBot
  , cooperateBot
  , defectBot
  , epsilonNaiveFairBot
  , epsilonNaiveFairDenominator
  , exploitBot
  , fairBot
  , punishBot
  )
import BotRandomness
  ( BotGenerator
  , drawStop
  , sampleBotUniform
  , seedBotGenerator
  , seedStopGenerator
  )
import Control.Monad (forM_, unless)
import Data.List (nub, sort, unfoldr)
import Data.Ratio (denominator, numerator, (%))
import Game (Action (C, D))
import Numeric (showHex)
import Simulation (BotRunResult (..), StopDecisions (..), runBot)
import Strategy (Bot, bot)
import TournamentSeeds (parseBotSeedHex, parseStopSeedHex)

runBaselineTests :: IO ()
runBaselineTests = do
  testRegistry
  testConstantBots
  testFairBot
  testCoinTossBot
  testEpsilonNaiveFairBot
  testExploitBot
  testPunishBot
  testBudgetBurnerBot
  testOutcomesThatDoNotDependOnStops
  testHeadToHeadAgainstReference

testRegistry :: IO ()
testRegistry = do
  let names = map baselineName baselines
      labels = map (baselineNameText . baselineName) baselines
  assertEqual
    "baseline registry order"
    [ Cooperate
    , Defect
    , Fair
    , CoinToss
    , EpsilonNaiveFair
    , Exploit
    , Punish
    , BudgetBurner
    ]
    names
  assertEqual
    "every baseline name is registered"
    [minBound .. maxBound]
    names
  assertEqual
    "baseline registry labels"
    [ "cooperate"
    , "defect"
    , "fair"
    , "coin_toss"
    , "epsilon_naive_fair"
    , "exploit"
    , "punish"
    , "budget_burner"
    ]
    labels
  assertEqual
    "baseline registry labels are unique"
    (length labels)
    (length (nub labels))

testConstantBots :: IO ()
testConstantBots = do
  cooperateAction <- runWithStops [] zeroGenerator cooperateBot defectBot
  defectAction <- runWithStops [] zeroGenerator defectBot cooperateBot
  assertEqual "CooperateBot cooperates" C cooperateAction
  assertEqual "DefectBot defects" D defectAction

testFairBot :: IO ()
testFairBot = do
  stoppedAction <- runWithStops [True] zeroGenerator fairBot defectBot
  copiedCooperation <- runWithStops [False] zeroGenerator fairBot cooperateBot
  copiedDefection <- runWithStops [False] zeroGenerator fairBot defectBot
  mutualAction <- runWithStops (calls 3) zeroGenerator fairBot fairBot
  assertEqual "FairBot cooperates when its simulation stops" C stoppedAction
  assertEqual "FairBot copies simulated cooperation" C copiedCooperation
  assertEqual "FairBot copies simulated defection" D copiedDefection
  assertEqual "FairBot cooperates with itself" C mutualAction

testCoinTossBot :: IO ()
testCoinTossBot = do
  assertEqual
    "CoinTossBot fixtures cover both outcomes"
    [0, 1]
    ( sort
        [ fst (sampleBotUniform 2 zeroGenerator)
        , fst (sampleBotUniform 2 alternateGenerator)
        ]
    )
  testCoinTossWith "zero seed" zeroGenerator
  testCoinTossWith "alternate seed" alternateGenerator
  where
    testCoinTossWith label initialGenerator = do
      let (outcome, expectedFinalGenerator) =
            sampleBotUniform 2 initialGenerator
          expectedAction = if outcome == 0 then C else D
      result <- runBot callLimit (StopDecisions []) initialGenerator coinTossBot cooperateBot
      assertEqual (label ++ " CoinTossBot action") expectedAction (botRunAction result)
      assertEqual
        (label ++ " CoinTossBot consumes one uniform draw")
        (nextWord expectedFinalGenerator)
        (nextWord (botRunFinalGenerator result))

-- | The specification's examples: epsilon-FairBot cooperates with itself, and
-- defects against DefectBot with probability 1 - epsilon. The second property
-- needs the bot's simulation to run, because a stopped simulation returns
-- 'Nothing' and the bot then cooperates.
testEpsilonNaiveFairBot :: IO ()
testEpsilonNaiveFairBot = do
  assertEqual "epsilon is one tenth" 10 epsilonNaiveFairDenominator
  let draws =
        map
          (fst . sampleBotUniform epsilonNaiveFairDenominator)
          fixtureGenerators
  assertTrue
    "epsilon fixtures include an unconditional-cooperation draw"
    (0 `elem` draws)
  assertTrue
    "epsilon fixtures include a mirroring draw"
    (any (/= 0) draws)
  forM_ (zip3 [0 :: Int ..] draws fixtureGenerators) $ \(index, draw, generator) -> do
    let label text =
          "EpsilonNaiveFairBot fixture " ++ show index ++ " " ++ text
    stoppedAction <- runWithStops [True] generator epsilonNaiveFairBot defectBot
    assertEqual (label "cooperates when its simulation stops") C stoppedAction
    simulatedAction <- runWithStops [False] generator epsilonNaiveFairBot defectBot
    assertEqual
      (label "defects against DefectBot unless epsilon fires")
      (if draw == 0 then C else D)
      simulatedAction
    forM_ [0 .. 5] $ \count -> do
      selfAction <-
        runWithStops (calls count) generator epsilonNaiveFairBot epsilonNaiveFairBot
      assertEqual
        (label ("cooperates with itself when " ++ show count ++ " calls run"))
        C
        selfAction

testExploitBot :: IO ()
testExploitBot = do
  exploitsCooperator <- runWithStops [False] zeroGenerator exploitBot cooperateBot
  testStopped <- runWithStops [True, False] zeroGenerator exploitBot cooperateBot
  bothStopped <- runWithStops [True, True] zeroGenerator exploitBot cooperateBot
  mirrorsDefector <- runWithStops [False, False] zeroGenerator exploitBot defectBot
  mirrorsFair <- runWithStops (calls 3) zeroGenerator exploitBot fairBot
  assertEqual
    "ExploitBot defects against an opponent that cooperates with DefectBot"
    D
    exploitsCooperator
  assertEqual "ExploitBot mirrors when its test simulation stops" C testStopped
  assertEqual "ExploitBot cooperates when both simulations stop" C bothStopped
  assertEqual "ExploitBot mirrors DefectBot" D mirrorsDefector
  assertEqual
    "ExploitBot mirrors FairBot once FairBot defects against DefectBot"
    C
    mirrorsFair

testPunishBot :: IO ()
testPunishBot = do
  punishesDefector <- runWithStops [False] zeroGenerator punishBot defectBot
  bothStopped <- runWithStops [True, True] zeroGenerator punishBot defectBot
  mirrorsCooperator <- runWithStops [False, False] zeroGenerator punishBot cooperateBot
  punishesExploiter <- runWithStops [False, False] zeroGenerator punishBot exploitBot
  mutualAction <- runWithStops (calls 6) zeroGenerator punishBot punishBot
  assertEqual
    "PunishBot defects against an opponent that defects on CooperateBot"
    D
    punishesDefector
  assertEqual "PunishBot cooperates when both simulations stop" C bothStopped
  assertEqual "PunishBot mirrors CooperateBot" C mirrorsCooperator
  assertEqual "PunishBot defects against ExploitBot" D punishesExploiter
  assertEqual "PunishBot cooperates with itself" C mutualAction

testBudgetBurnerBot :: IO ()
testBudgetBurnerBot = do
  forM_ [0 .. 5] $ \count -> do
    result <-
      runBot
        callLimit
        (StopDecisions (replicate count False ++ [True]))
        zeroGenerator
        budgetBurnerBot
        cooperateBot
    assertEqual
      ("BudgetBurner defects after " ++ show count ++ " self-simulations")
      D
      (botRunAction result)
    assertEqual
      "BudgetBurner's chain takes one decision per call"
      []
      (remainingStops result)
  ignoresOpponent <- runWithStops (calls 5) zeroGenerator budgetBurnerBot failingBot
  assertEqual "BudgetBurner never runs its opponent" D ignoresOpponent
  -- The self-simulation chain makes one call per level, so even an unusually
  -- long chain finishes quickly.
  longChain <- runWithStops (calls 10000) zeroGenerator budgetBurnerBot cooperateBot
  assertEqual "BudgetBurner finishes a long chain" D longChain

-- | Outcomes fixed for every stop stream and every bot generator: the
-- constant bots, and mutual cooperation among the baselines that never defect
-- first. These are the head-to-head results that the stop decisions cannot
-- change; 'testHeadToHeadAgainstReference' covers every other pairing.
testOutcomesThatDoNotDependOnStops :: IO ()
testOutcomesThatDoNotDependOnStops =
  forM_ fixedOutcomes $ \(self, opponent, expected) ->
    forM_ fixtureStopStreams $ \(streamLabel, stops) ->
      forM_ (take 4 fixtureGenerators) $ \generator -> do
        action <- runWithStops stops generator (botFor self) (botFor opponent)
        assertEqual
          ( baselineNameText self
              ++ " vs "
              ++ baselineNameText opponent
              ++ " with "
              ++ streamLabel
          )
          expected
          action
  where
    fixedOutcomes =
      [ (constant, opponent, action)
      | (constant, action) <- [(Cooperate, C), (Defect, D), (BudgetBurner, D)]
      , opponent <- [minBound .. maxBound]
      ]
        ++ [ (self, opponent, C)
           | self <- conditionalCooperators
           , opponent <- Cooperate : conditionalCooperators
           ]
    conditionalCooperators = [Fair, EpsilonNaiveFair, Punish]

-- | Compare every ordered pairing, including the randomized baselines, with
-- 'referenceAction'. The chosen action, the number of stop decisions taken,
-- and the generator position after the run must all match, so the bots also
-- make the documented simulate calls and random draws in the documented order.
-- Each call takes exactly one decision, so the run's simulate-call count must
-- equal the decisions taken.
testHeadToHeadAgainstReference :: IO ()
testHeadToHeadAgainstReference =
  forM_ baselines $ \self ->
    forM_ baselines $ \opponent ->
      forM_ fixtureStopStreams $ \(streamLabel, stops) ->
        forM_ (zip [0 :: Int ..] (take 10 fixtureGenerators)) $ \(index, generator) -> do
          let (expectedAction, expectedStops, expectedGenerator) =
                referenceAction
                  stops
                  (baselineName self)
                  (baselineName opponent)
                  generator
              label =
                baselineNameText (baselineName self)
                  ++ " vs "
                  ++ baselineNameText (baselineName opponent)
                  ++ " with "
                  ++ streamLabel
                  ++ " and fixture "
                  ++ show index
          result <-
            runBot callLimit (StopDecisions stops) generator (baselineBot self) (baselineBot opponent)
          assertEqual (label ++ " action") expectedAction (botRunAction result)
          assertEqual
            (label ++ " stop decisions taken")
            (length stops - length expectedStops)
            (length stops - length (remainingStops result))
          assertEqual
            (label ++ " simulate calls")
            (length stops - length expectedStops)
            (botRunSimulateCalls result)
          assertEqual
            (label ++ " random draws")
            (nextWord expectedGenerator)
            (nextWord (botRunFinalGenerator result))

-- | A pure restatement of each baseline's documented behavior. It works with
-- names instead of 'Bot' values and passes the stop decisions and the
-- generator explicitly, so it checks the monadic implementations without
-- sharing their code. Every simulate call takes the next stop decision; the
-- simulated bot takes its own decisions before the caller continues.
referenceAction
  :: [Bool]
  -> BaselineName
  -> BaselineName
  -> BotGenerator
  -> (Action, [Bool], BotGenerator)
referenceAction stops self opponent generator =
  case self of
    Cooperate -> (C, stops, generator)
    Defect -> (D, stops, generator)
    Fair -> mirror stops generator
    CoinToss ->
      let (outcome, next) = sampleBotUniform 2 generator
       in (if outcome == 0 then C else D, stops, next)
    EpsilonNaiveFair ->
      let (draw, next) =
            sampleBotUniform epsilonNaiveFairDenominator generator
       in if draw == 0 then (C, stops, next) else mirror stops next
    Exploit ->
      case simulateReference opponent Defect stops generator of
        (Just C, laterStops, next) -> (D, laterStops, next)
        (_, laterStops, next) -> mirror laterStops next
    Punish ->
      case simulateReference opponent Cooperate stops generator of
        (Just D, laterStops, next) -> (D, laterStops, next)
        (_, laterStops, next) -> mirror laterStops next
    BudgetBurner ->
      let (_, laterStops, next) =
            simulateReference BudgetBurner opponent stops generator
       in (D, laterStops, next)
  where
    simulateReference _ _ [] _ =
      error "the reference ran out of stop decisions"
    simulateReference target counterfactual (stop : laterStops) current
      | stop = (Nothing, laterStops, current)
      | otherwise =
          let (action, remaining, next) =
                referenceAction laterStops target counterfactual current
           in (Just action, remaining, next)

    mirror currentStops current =
      case simulateReference opponent self currentStops current of
        (Just action, laterStops, next) -> (action, laterStops, next)
        (Nothing, laterStops, next) -> (C, laterStops, next)

-- | Finite stop-decision lists: scripted patterns, and draws from fixed stop
-- seeds at three probabilities. Every list is long enough for any baseline
-- pairing; a run that used them up would fail its test.
fixtureStopStreams :: [(String, [Bool])]
fixtureStopStreams =
  [ ("every call stopping", stopsAfter 0)
  , ("one call running", stopsAfter 1)
  , ("three calls running", stopsAfter 3)
  , ("eight calls running", stopsAfter 8)
  , ("a stop before two running calls", [True, False, False] ++ stopsAfter 0)
  ]
    ++ [ ( "stop seed " ++ show index ++ " at probability " ++ ratioText probability
         , take fixtureStreamLength (randomStops probability index)
         )
       | probability <- [1 % 5, 1 % 2, 1 % 20]
       , index <- [0 .. 9]
       ]
  where
    stopsAfter count = take fixtureStreamLength (calls count)
    ratioText probability =
      show (numerator probability) ++ "/" ++ show (denominator probability)

fixtureStreamLength :: Int
fixtureStreamLength = 2000

-- | Decisions that let the first @count@ calls run and stop every later call.
calls :: Int -> [Bool]
calls count = replicate count False ++ repeat True

randomStops :: Rational -> Integer -> [Bool]
randomStops probability index =
  unfoldr (Just . drawStop probability) (seedStopGenerator seed)
  where
    seed =
      case parseStopSeedHex (fixtureSeedHex index) of
        Left message -> error ("invalid baseline test stop seed: " ++ message)
        Right parsed -> parsed

botFor :: BaselineName -> Bot
botFor name =
  case [baselineBot baseline | baseline <- baselines, baselineName baseline == name] of
    found : _ -> found
    [] -> error ("unregistered baseline " ++ show name)

runWithStops :: [Bool] -> BotGenerator -> Bot -> Bot -> IO Action
runWithStops stops generator target opponent = do
  result <- runBot callLimit (StopDecisions stops) generator target opponent
  pure (botRunAction result)

-- | Above any call count the baseline tests produce.
callLimit :: Int
callLimit = 1000000

remainingStops :: BotRunResult -> [Bool]
remainingStops result =
  case botRunRemainingStops result of
    StopDecisions stops -> stops

failingBot :: Bot
failingBot = bot (\_ -> error "the opponent was run")

zeroGenerator :: BotGenerator
zeroGenerator = generatorFromHex (replicate 64 '0')

alternateGenerator :: BotGenerator
alternateGenerator = generatorFromHex (replicate 64 'f')

-- | Forty fixed generators with seeds 0 through 39.
fixtureGenerators :: [BotGenerator]
fixtureGenerators = map (generatorFromHex . fixtureSeedHex) [0 .. 39]

-- | A 64-digit hexadecimal seed holding the given index.
fixtureSeedHex :: Integer -> String
fixtureSeedHex index =
  let digits = showHex index ""
   in replicate (64 - length digits) '0' ++ digits

generatorFromHex :: String -> BotGenerator
generatorFromHex encoded =
  case parseBotSeedHex encoded of
    Left message -> error ("invalid baseline test seed: " ++ message)
    Right seed -> seedBotGenerator seed

-- | 'BotGenerator' has no 'Eq' instance. Compare two generators by the next
-- full 64-bit word each would produce.
nextWord :: BotGenerator -> Integer
nextWord = fst . sampleBotUniform generatorComparisonBound

generatorComparisonBound :: Integer
generatorComparisonBound = 18446744073709551616

assertTrue :: String -> Bool -> IO ()
assertTrue label condition =
  unless condition $
    ioError (userError label)

assertEqual :: (Eq value, Show value) => String -> value -> value -> IO ()
assertEqual label expected actual =
  unless (expected == actual) $
    ioError . userError $
      label ++ ": expected " ++ show expected ++ ", got " ++ show actual
