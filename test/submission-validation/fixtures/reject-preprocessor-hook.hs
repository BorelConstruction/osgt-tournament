{-# OPTIONS_GHC -F -pgmF osgt-validation-hook #-}

module Submission (submission) where

import GameAPI

submission :: Bot
submission = bot (const (pure C))
