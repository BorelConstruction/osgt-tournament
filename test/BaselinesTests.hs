module BaselinesTests (runBaselineTests) where

import Baselines
  ( Baseline (..)
  , BaselineName (..)
  , baselineNameText
  , baselines
  , coinTossBot
  , cooperateBot
  , defectBot
  , fairBot
  )
import BotRandomness
  ( BotGenerator
  , sampleBotUniform
  , seedBotGenerator
  )
import Control.Monad (unless)
import Data.List (nub, sort)
import Game (Action (C, D))
import Simulation (runBot)
import Strategy (Bot)
import TournamentSeeds (parseBotSeedHex)

runBaselineTests :: IO ()
runBaselineTests = do
  testRegistry
  testConstantBots
  testFairBot
  testCoinTossBot

testRegistry :: IO ()
testRegistry = do
  let names = map baselineName baselines
      labels = map (baselineNameText . baselineName) baselines
  assertEqual
    "baseline registry order"
    [Cooperate, Defect, Fair, CoinToss]
    names
  assertEqual
    "baseline registry labels"
    ["cooperate", "defect", "fair", "coin_toss"]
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

runAction :: Integer -> BotGenerator -> Bot -> Bot -> IO Action
runAction depth generator target opponent = do
  (action, _) <- runBot depth generator target opponent
  pure action

zeroGenerator :: BotGenerator
zeroGenerator = generatorFromHex (replicate 64 '0')

alternateGenerator :: BotGenerator
alternateGenerator = generatorFromHex (replicate 64 'f')

generatorFromHex :: String -> BotGenerator
generatorFromHex encoded =
  case parseBotSeedHex encoded of
    Left message -> error ("invalid baseline test seed: " ++ message)
    Right seed -> seedBotGenerator seed

generatorComparisonBound :: Integer
generatorComparisonBound = 18446744073709551616

assertEqual :: (Eq value, Show value) => String -> value -> value -> IO ()
assertEqual label expected actual =
  unless (expected == actual) $
    ioError . userError $
      label ++ ": expected " ++ show expected ++ ", got " ++ show actual
