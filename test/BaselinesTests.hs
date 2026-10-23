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
  , sampleBotUniform
  , seedBotGenerator
  )
import Control.Monad (forM_, unless)
import Data.List (nub, sort)
import Game (Action (C, D))
import Numeric (showHex)
import Simulation (runBot)
import Strategy (Bot, bot)
import TournamentSeeds (parseBotSeedHex)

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
  testDeterministicHeadToHead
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
  cooperateAction <- runAction 0 zeroGenerator cooperateBot defectBot
  defectAction <- runAction 0 zeroGenerator defectBot cooperateBot
  assertEqual "CooperateBot cooperates" C cooperateAction
  assertEqual "DefectBot defects" D defectAction

testFairBot :: IO ()
testFairBot = do
  cutoffAction <- runAction 0 zeroGenerator fairBot defectBot
  copiedCooperation <- runAction 1 zeroGenerator fairBot cooperateBot
  copiedDefection <- runAction 1 zeroGenerator fairBot defectBot
  mutualAction <- runAction 4 zeroGenerator fairBot fairBot
  assertEqual "FairBot cooperates at the simulation cutoff" C cutoffAction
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
          (expectedNext, _) =
            sampleBotUniform generatorComparisonBound expectedFinalGenerator
      (actualAction, actualFinalGenerator) <-
        runBot 0 initialGenerator coinTossBot cooperateBot
      let (actualNext, _) =
            sampleBotUniform generatorComparisonBound actualFinalGenerator
      assertEqual (label ++ " CoinTossBot action") expectedAction actualAction
      assertEqual
        (label ++ " CoinTossBot consumes one uniform draw")
        expectedNext
        actualNext

-- | The specification's examples: epsilon-FairBot cooperates with itself, and
-- defects against DefectBot with probability 1 - epsilon. The second property
-- needs a positive depth, because a cutoff simulation returns 'Nothing' and
-- the bot then cooperates.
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
    cutoffAction <- runAction 0 generator epsilonNaiveFairBot defectBot
    assertEqual (label "cooperates at the simulation cutoff") C cutoffAction
    forM_ [1, 3] $ \depth -> do
      action <- runAction depth generator epsilonNaiveFairBot defectBot
      assertEqual
        (label ("defects against DefectBot unless epsilon fires, depth " ++ show depth))
        (if draw == 0 then C else D)
        action
    forM_ [0 .. 5] $ \depth -> do
      selfAction <-
        runAction depth generator epsilonNaiveFairBot epsilonNaiveFairBot
      assertEqual
        (label ("cooperates with itself at depth " ++ show depth))
        C
        selfAction

testExploitBot :: IO ()
testExploitBot = do
  cutoffAction <- runAction 0 zeroGenerator exploitBot cooperateBot
  exploitsCooperator <- runAction 1 zeroGenerator exploitBot cooperateBot
  mirrorsDefector <- runAction 1 zeroGenerator exploitBot defectBot
  mirrorsFair <- runAction 2 zeroGenerator exploitBot fairBot
  assertEqual "ExploitBot cooperates at the simulation cutoff" C cutoffAction
  assertEqual
    "ExploitBot defects against an opponent that cooperates with DefectBot"
    D
    exploitsCooperator
  assertEqual "ExploitBot mirrors DefectBot" D mirrorsDefector
  assertEqual
    "ExploitBot mirrors FairBot once FairBot defects against DefectBot"
    C
    mirrorsFair

testPunishBot :: IO ()
testPunishBot = do
  cutoffAction <- runAction 0 zeroGenerator punishBot defectBot
  punishesDefector <- runAction 1 zeroGenerator punishBot defectBot
  mirrorsCooperator <- runAction 3 zeroGenerator punishBot cooperateBot
  punishesExploiter <- runAction 2 zeroGenerator punishBot exploitBot
  mutualAction <- runAction 4 zeroGenerator punishBot punishBot
  assertEqual "PunishBot cooperates at the simulation cutoff" C cutoffAction
  assertEqual
    "PunishBot defects against an opponent that defects on CooperateBot"
    D
    punishesDefector
  assertEqual "PunishBot mirrors CooperateBot" C mirrorsCooperator
  assertEqual "PunishBot defects against ExploitBot" D punishesExploiter
  assertEqual "PunishBot cooperates with itself" C mutualAction

testBudgetBurnerBot :: IO ()
testBudgetBurnerBot = do
  forM_ [0 .. 5] $ \depth -> do
    action <- runAction depth zeroGenerator budgetBurnerBot cooperateBot
    assertEqual
      ("BudgetBurner defects at depth " ++ show depth)
      D
      action
  ignoresOpponent <- runAction 5 zeroGenerator budgetBurnerBot failingBot
  assertEqual "BudgetBurner never runs its opponent" D ignoresOpponent
  -- The self-simulation chain makes one call per level, so even an unusually
  -- large sampled depth finishes quickly.
  deepAction <- runAction 10000 zeroGenerator budgetBurnerBot cooperateBot
  assertEqual "BudgetBurner finishes at a large depth" D deepAction

-- | Known actions for every ordered pairing of the six deterministic
-- baselines. Each string is one row bot's action against each column bot.
-- Rows and columns both follow 'deterministicBaselines'.
--
-- Every simulating baseline cooperates at its own depth cutoff. A depth-zero
-- copy of an opponent therefore looks exploitable to ExploitBot. As a result,
-- ExploitBot defects against everything at depth one and against itself at
-- every positive depth. ExploitBot and FairBot alternate by depth parity: at
-- odd depths ExploitBot defects and FairBot cooperates; at even positive
-- depths the roles reverse. From depth three on, odd depths repeat the
-- depth-three row set and even depths repeat the depth-four row set.
deterministicActionTable :: [(Integer, [String])]
deterministicActionTable =
  [ (0, ["CCCCCC", "DDDDDD", "CCCCCC", "CCCCCC", "CCCCCC", "DDDDDD"])
  , (1, ["CCCCCC", "DDDDDD", "CDCCCD", "DDDDDD", "CDCCCD", "DDDDDD"])
  , (2, ["CCCCCC", "DDDDDD", "CDCDCD", "DDCDCD", "CDCDCD", "DDDDDD"])
  , (3, ["CCCCCC", "DDDDDD", "CDCCCD", "DDDDDD", "CDCDCD", "DDDDDD"])
  , (4, ["CCCCCC", "DDDDDD", "CDCDCD", "DDCDDD", "CDCDCD", "DDDDDD"])
  , (5, ["CCCCCC", "DDDDDD", "CDCCCD", "DDDDDD", "CDCDCD", "DDDDDD"])
  ]

deterministicBaselines :: [Baseline]
deterministicBaselines =
  filter
    ((`notElem` [CoinToss, EpsilonNaiveFair]) . baselineName)
    baselines

testDeterministicHeadToHead :: IO ()
testDeterministicHeadToHead =
  forM_ deterministicActionTable $ \(depth, rows) -> do
    assertEqual
      ("deterministic table row count at depth " ++ show depth)
      (length deterministicBaselines)
      (length rows)
    forM_ (zip deterministicBaselines rows) $ \(self, row) -> do
      actions <-
        mapM
          (runAction depth zeroGenerator (baselineBot self) . baselineBot)
          deterministicBaselines
      assertEqual
        ( baselineNameText (baselineName self)
            ++ " against the deterministic baselines at depth "
            ++ show depth
        )
        row
        (concatMap show actions)

-- | Compare every ordered pairing, including the randomized baselines, with
-- 'referenceAction'. Both the chosen action and the generator position after
-- the run must match, so the bots also make the documented random draws in
-- the documented order.
testHeadToHeadAgainstReference :: IO ()
testHeadToHeadAgainstReference =
  forM_ baselines $ \self ->
    forM_ baselines $ \opponent ->
      forM_ [0 .. 6] $ \depth ->
        forM_ (zip [0 :: Int ..] fixtureGenerators) $ \(index, generator) -> do
          let (expectedAction, expectedGenerator) =
                referenceAction
                  depth
                  (baselineName self)
                  (baselineName opponent)
                  generator
              label =
                baselineNameText (baselineName self)
                  ++ " vs "
                  ++ baselineNameText (baselineName opponent)
                  ++ " at depth "
                  ++ show depth
                  ++ " with fixture "
                  ++ show index
          (actualAction, actualGenerator) <-
            runBot depth generator (baselineBot self) (baselineBot opponent)
          assertEqual (label ++ " action") expectedAction actualAction
          assertEqual
            (label ++ " random draws")
            (nextWord expectedGenerator)
            (nextWord actualGenerator)

-- | A pure restatement of each baseline's documented behavior. It works with
-- names instead of 'Bot' values and passes the generator explicitly, so it
-- checks the monadic implementations without sharing their code.
referenceAction
  :: Integer
  -> BaselineName
  -> BaselineName
  -> BotGenerator
  -> (Action, BotGenerator)
referenceAction depth self opponent generator =
  case self of
    Cooperate -> (C, generator)
    Defect -> (D, generator)
    Fair -> mirror generator
    CoinToss ->
      let (outcome, next) = sampleBotUniform 2 generator
       in (if outcome == 0 then C else D, next)
    EpsilonNaiveFair ->
      let (draw, next) =
            sampleBotUniform epsilonNaiveFairDenominator generator
       in if draw == 0 then (C, next) else mirror next
    Exploit ->
      case simulateReference opponent Defect generator of
        (Just C, next) -> (D, next)
        (_, next) -> mirror next
    Punish ->
      case simulateReference opponent Cooperate generator of
        (Just D, next) -> (D, next)
        (_, next) -> mirror next
    BudgetBurner ->
      let (_, next) = simulateReference BudgetBurner opponent generator
       in (D, next)
  where
    simulateReference target counterfactual current
      | depth == 0 = (Nothing, current)
      | otherwise =
          let (action, next) =
                referenceAction (depth - 1) target counterfactual current
           in (Just action, next)

    mirror current =
      case simulateReference opponent self current of
        (Just action, next) -> (action, next)
        (Nothing, next) -> (C, next)

runAction :: Integer -> BotGenerator -> Bot -> Bot -> IO Action
runAction depth generator target opponent = do
  (action, _) <- runBot depth generator target opponent
  pure action

failingBot :: Bot
failingBot = bot (\_ -> error "the opponent was run")

zeroGenerator :: BotGenerator
zeroGenerator = generatorFromHex (replicate 64 '0')

alternateGenerator :: BotGenerator
alternateGenerator = generatorFromHex (replicate 64 'f')

-- | Forty fixed generators with seeds 0 through 39.
fixtureGenerators :: [BotGenerator]
fixtureGenerators = map indexedGenerator [0 .. 39]
  where
    indexedGenerator :: Integer -> BotGenerator
    indexedGenerator index =
      let digits = showHex index ""
       in generatorFromHex (replicate (64 - length digits) '0' ++ digits)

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
