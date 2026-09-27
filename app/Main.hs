module Main (main) where

import ExampleStrategies
  ( alwaysCooperate
  , alwaysDefect
  , copySimulatedOpponent
  )
import Game (payoff)
import GameAPI (Action, Bot)
import Randomness (seedGenerator)
import Simulation (runBot)

main :: IO ()
main = do
  putStrLn "Fixed-depth Prisoner's Dilemma examples"
  printMatch "AlwaysCooperate vs AlwaysDefect" 0 alwaysCooperate alwaysDefect
  printMatch "CopySimulatedOpponent vs AlwaysDefect (cut off)" 0 copySimulatedOpponent alwaysDefect
  printMatch "CopySimulatedOpponent vs AlwaysDefect" 2 copySimulatedOpponent alwaysDefect
  printMatch "CopySimulatedOpponent vs itself (cut off)" 0 copySimulatedOpponent copySimulatedOpponent
  printMatch "CopySimulatedOpponent vs itself" 4 copySimulatedOpponent copySimulatedOpponent

printMatch :: String -> Int -> Bot -> Bot -> IO ()
printMatch label depth leftBot rightBot = do
  (leftAction, _) <- runBot depth (seedGenerator 20260926) leftBot rightBot
  (rightAction, _) <- runBot depth (seedGenerator 20260927) rightBot leftBot
  putStrLn $
    label
      ++ ": actions "
      ++ showActions leftAction rightAction
      ++ ", payoffs "
      ++ show (payoff leftAction rightAction)

showActions :: Action -> Action -> String
showActions leftAction rightAction =
  "(" ++ show leftAction ++ "," ++ show rightAction ++ ")"
