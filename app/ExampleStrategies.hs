module ExampleStrategies
  ( alwaysCooperate
  , alwaysDefect
  , copySimulatedOpponent
  ) where

import GameAPI

alwaysCooperate :: Bot
alwaysCooperate = bot (const (finish C))

alwaysDefect :: Bot
alwaysDefect = bot (const (finish D))

-- The recursive top-level binding supplies this bot itself as the opponent's
-- counterfactual opponent without exposing either Bot's implementation.
copySimulatedOpponent :: Bot
copySimulatedOpponent = bot $ \opponent ->
  simulate opponent copySimulatedOpponent $ \result ->
    case result of
      Nothing -> finish C
      Just action -> finish action
