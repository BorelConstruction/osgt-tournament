module Submission (helper) where

import GameAPI

submission :: Bot
submission = bot (const (pure C))

helper :: Bot
helper = submission
