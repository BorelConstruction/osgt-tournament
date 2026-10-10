module Submission (submission) where

import GameAPI
import qualified GHC.Internal.Data.List as InternalList

submission :: Bot
submission =
  bot (const (pure (if InternalList.null ([] :: [()]) then C else D)))
