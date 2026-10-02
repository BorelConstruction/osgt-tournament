{-# LANGUAGE Safe #-}

module Submission (submission) where

import GameAPI

-- Text such as {-# OPTIONS_GHC -F -pgmF bad-hook #-} is inert in a comment.
{-
Nested comment text is inert too:
  {- {-# LANGUAGE CPP #-} -}
-}
submission :: Bot
submission = bot (const (pure C))
