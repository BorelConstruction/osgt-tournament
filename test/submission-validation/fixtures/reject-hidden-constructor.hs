module Submission (submission) where

import GameAPI (Action (C), Bot (HiddenBot), bot)

submission :: Bot
submission = bot (const (pure C))
