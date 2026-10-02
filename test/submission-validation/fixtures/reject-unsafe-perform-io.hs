module Submission (submission) where

import GameAPI
import System.IO.Unsafe (unsafePerformIO)

submission :: Bot
submission = unsafePerformIO (pure (bot (const (pure C))))
