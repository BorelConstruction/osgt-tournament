module Submission (submission) where

import GameAPI

-- Fails whenever it runs, including when another bot simulates it.
submission :: Bot
submission = bot (const (error "deliberate failure\nsecond line"))
