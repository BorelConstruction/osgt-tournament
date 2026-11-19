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

-- | A strategy computation runs against the context supplied by the runner
-- runtime. Its constructor is not available through the submission API.
newtype StrategyM a = HiddenM (Env -> IO a)

-- | The operations available while one final bot run executes. The runner
-- creates them once per run, and every nested simulation in the run shares
-- them: all calls to 'uniform' update the same random generator, and every
-- 'simulate' call, at any nesting level, counts toward the run's limit and
-- takes the run's next stop decision.
data Env = Env
  { runUniformOperation :: Integer -> IO Integer
  , -- | Called once at the start of every 'simulate' call. It counts the
    -- call, ends the run when the count goes over the run's limit, and
    -- otherwise takes the run's next stop decision. 'True' means the call
    -- stops: it returns 'Nothing' without running its child.
    beginSimulateCall :: IO Bool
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
