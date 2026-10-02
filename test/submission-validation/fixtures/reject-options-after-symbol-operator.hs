module Submission (submission) where

import GameAPI

infixl 5 |--
(|--) :: Action -> Action -> Action
(|--) left _ = left

marker :: Action
marker = C |-- {-# OPTIONS_GHC -O2 #-} D

submission :: Bot
submission = bot (const (pure marker))
