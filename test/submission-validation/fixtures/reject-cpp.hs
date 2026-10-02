{-# LANGUAGE CPP #-}

module Submission (submission) where

import GameAPI

#if 1
submission :: Bot
submission = bot (const (pure C))
#endif
