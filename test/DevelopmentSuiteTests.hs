module DevelopmentSuiteTests (runDevelopmentSuiteTests) where

import Baselines (BaselineName (..))
import Control.Monad (unless)
import Data.List (nub)
import DevelopmentSuite
  ( DevelopmentMatch (..)
  , SubmissionPosition (..)
  , developmentMatches
  , developmentRepetitionsPerPosition
  , developmentSimulationDepthStopProbability
  )
import TournamentSeeds (MatchId (..))

runDevelopmentSuiteTests :: IO ()
runDevelopmentSuiteTests = do
  assertEqual "fixed repetitions" 10 developmentRepetitionsPerPosition
  assertEqual "fixed depth stop probability" (1 / 3) developmentSimulationDepthStopProbability
  assertEqual "development match count" 80 (length developmentMatches)
  assertEqual "development match IDs" [1 .. 80] (map matchIdentifier developmentMatches)
  assertEqual
    "development match IDs are unique"
    80
    (length (nub (map matchIdentifier developmentMatches)))
  assertBlock Cooperate 1
  assertBlock Defect 21
  assertBlock Fair 41
  assertBlock CoinToss 61

assertBlock :: BaselineName -> Integer -> IO ()
assertBlock name firstIdentifier = do
  let matches = filter ((== name) . developmentMatchBaseline) developmentMatches
      expectedIdentifiers = [firstIdentifier .. firstIdentifier + 19]
      expectedPositions =
        replicate developmentRepetitionsPerPosition SubmissionA
          ++ replicate developmentRepetitionsPerPosition SubmissionB
      expectedRepetitions =
        [1 .. developmentRepetitionsPerPosition]
          ++ [1 .. developmentRepetitionsPerPosition]
  assertEqual (show name ++ " IDs") expectedIdentifiers (map matchIdentifier matches)
  assertEqual
    (show name ++ " positions")
    expectedPositions
    (map developmentMatchSubmissionPosition matches)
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
