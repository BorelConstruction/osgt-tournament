module DevelopmentSuiteTests (runDevelopmentSuiteTests) where

import Baselines (BaselineName (..))
import Control.Monad (unless)
import Data.List (nub)
import DevelopmentSuite
  ( DevelopmentMatch (..)
  , developmentMatches
  , developmentRepetitionsPerBaseline
  , developmentSimulateCallLimit
  , developmentSimulationDepthStopProbability
  )
import TournamentSeeds (MatchId (..))

runDevelopmentSuiteTests :: IO ()
runDevelopmentSuiteTests = do
  assertEqual "fixed repetitions" 10 developmentRepetitionsPerBaseline
  assertEqual "fixed simulation stop probability" (1 / 5) developmentSimulationDepthStopProbability
  assertEqual "fixed simulate-call limit" 100000 developmentSimulateCallLimit
  assertEqual "development match count" 80 (length developmentMatches)
  assertEqual "development match IDs" [1 .. 80] (map matchIdentifier developmentMatches)
  assertEqual
    "development match IDs are unique"
    80
    (length (nub (map matchIdentifier developmentMatches)))
  assertBlock Cooperate 1
  assertBlock Defect 11
  assertBlock Fair 21
  assertBlock CoinToss 31
  assertBlock EpsilonNaiveFair 41
  assertBlock Exploit 51
  assertBlock Punish 61
  assertBlock BudgetBurner 71

assertBlock :: BaselineName -> Integer -> IO ()
assertBlock name firstIdentifier = do
  let matches = filter ((== name) . developmentMatchBaseline) developmentMatches
      expectedIdentifiers = [firstIdentifier .. firstIdentifier + 9]
      expectedRepetitions = [1 .. developmentRepetitionsPerBaseline]
  assertEqual (show name ++ " IDs") expectedIdentifiers (map matchIdentifier matches)
  assertEqual
    (show name ++ " repetitions")
    expectedRepetitions
    (map developmentMatchRepetition matches)

matchIdentifier :: DevelopmentMatch -> Integer
matchIdentifier developmentMatch =
  case developmentMatchId developmentMatch of
    MatchId identifier -> fromIntegral identifier

assertEqual :: (Eq value, Show value) => String -> value -> value -> IO ()
assertEqual label expected actual =
  unless (expected == actual) $
    ioError . userError $
      label ++ ": expected " ++ show expected ++ ", got " ++ show actual
