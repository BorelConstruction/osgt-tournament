module ANameOtherThanSubmission (submission) where

import GameAPI

submission :: Bot
submission = bot (const (pure C))
