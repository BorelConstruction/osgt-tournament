module Game
  ( Action (..)
  , payoff
  ) where

-- | The two available actions in the initial Prisoner's Dilemma.
data Action = C | D
  deriving (Eq, Show)

-- | Return the payoffs for the first and second player, respectively.
payoff :: Action -> Action -> (Int, Int)
payoff C C = (2, 2)
payoff C D = (0, 3)
payoff D C = (3, 0)
payoff D D = (1, 1)
