module SubmissionPragmas
  ( checkSourcePragmas
  ) where

data Position = Position !Int !Int

-- | Reject a submission as soon as its source contains the literal pragma
-- opener. This deliberately includes comments, string literals, and malformed text.
checkSourcePragmas :: String -> Either String ()
checkSourcePragmas source =
  scanSource initialPosition (dropLeadingBom source)
  where
    initialPosition = Position 1 1

-- | Ignore an optional UTF-8 byte-order mark, which GHC accepts before the
-- source proper and which should not shift user-facing source positions.
dropLeadingBom :: String -> String
dropLeadingBom ('\xfeff' : remaining) = remaining
dropLeadingBom source = source

-- | Find the first literal pragma opener without interpreting Haskell syntax;
-- the policy intentionally applies to every textual occurrence.
scanSource :: Position -> String -> Either String ()
scanSource _ [] = Right ()
scanSource position ('{' : '-' : '#' : _) =
  Left
    ( atPosition
        position
        "source pragmas are not permitted: found `{-#`"
    )
scanSource position input =
  let (nextPosition, remaining) = advanceOne position input
   in scanSource nextPosition remaining

-- | Consume one source character while updating its diagnostic position, with
-- Windows CRLF counted as a single line ending.
advanceOne :: Position -> String -> (Position, String)
advanceOne (Position line _) ('\r' : '\n' : remaining) =
  (Position (line + 1) 1, remaining)
advanceOne (Position line _) ('\r' : remaining) =
  (Position (line + 1) 1, remaining)
advanceOne (Position line _) ('\n' : remaining) =
  (Position (line + 1) 1, remaining)
advanceOne (Position line column) (_ : remaining) =
  (Position line (column + 1), remaining)
advanceOne position [] = (position, [])

-- | Attach a one-based source location to a validation diagnostic.
atPosition :: Position -> String -> String
atPosition (Position line column) message =
  message
    ++ " at line "
    ++ show line
    ++ ", column "
    ++ show column
