{-# LANGUAGE Safe #-}

module Strategy
  ( Bot (..)
  , StrategyM (..)
  , Env (..)
  , bot
  ) where

import Game (Action)

-- | A submitted bot chooses an action after receiving another bot that it may
-- simulate. Submitted code can use 'Bot' values but cannot inspect how they
-- are represented.
data Bot = HiddenBot (Bot -> StrategyM Action)

-- | A strategy computation runs against the context supplied by the trusted
-- runtime. Its constructor is not available through the submission API.
newtype StrategyM a = HiddenM (Env -> IO a)

-- | Information available while one bot call runs. All calls to 'uniform' update the
-- same random generator, including calls made inside nested simulations.
data Env = Env
  { remainingSimulationDepth :: !Integer
  , runUniformOperation :: Integer -> IO Integer
  }

instance Functor StrategyM where
  fmap transform (HiddenM action) =
    HiddenM $ \environment ->
      fmap transform (action environment)

instance Applicative StrategyM where
  pure value = HiddenM $ \_ -> pure value
  HiddenM makeFunction <*> HiddenM makeArgument =
    HiddenM $ \environment -> do
      function <- makeFunction environment
      argument <- makeArgument environment
      pure (function argument)

instance Monad StrategyM where
  HiddenM action >>= continue =
    HiddenM $ \environment -> do
      value <- action environment
      case continue value of
        HiddenM nextAction -> nextAction environment

-- | Construct a bot without exposing its representation to submissions.
bot :: (Bot -> StrategyM Action) -> Bot
bot = HiddenBot
