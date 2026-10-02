module Submission (submission) where

import Game (Action (C))
import Strategy (Bot, bot)

submission :: Bot
submission = bot (const (pure C))
