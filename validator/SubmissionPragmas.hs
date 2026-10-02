module SubmissionPragmas
  ( checkSourcePragmas
  ) where

import Data.Char
  ( isAlphaNum
  , isLetter
  , isPrint
  , isPunctuation
  , isSpace
  , isSymbol
  , ord
  , toLower
  )

data Position = Position !Int !Int

-- | Scan source before GHC runs, rejecting active pragmas that could weaken the
-- rules while ignoring pragma-shaped text inside comments and literals.
checkSourcePragmas :: String -> Either String ()
checkSourcePragmas source = scanNormal initialPosition sourceWithoutBom
  where
    initialPosition = Position 1 1
    sourceWithoutBom =
      case source of
        '\xfeff' : rest -> rest
        _ -> source

-- Walk source text in normal lexical context, skipping comments and literals so
-- only real `{-# ... #-}` pragmas are collected and checked.
scanNormal :: Position -> String -> Either String ()
scanNormal _ [] = Right ()
scanNormal position ('{' : '-' : '#' : rest) = do
  let bodyPosition = advanceColumns 3 position
  (body, nextPosition, remaining) <-
    collectPragma position bodyPosition [] rest
  checkPragma position body
  scanNormal nextPosition remaining
scanNormal position ('{' : '-' : rest) = do
  (nextPosition, remaining) <-
    skipBlockComment position 1 (advanceColumns 2 position) rest
  scanNormal nextPosition remaining
scanNormal position input@('-' : '-' : _)
  | startsLineComment input =
      let (nextPosition, remaining) = skipLineComment position input
       in scanNormal nextPosition remaining
scanNormal position input@('"' : _) = do
  (nextPosition, remaining) <- skipStringLiteral position input
  scanNormal nextPosition remaining
scanNormal position input@('\'' : rest) = do
  characterResult <- classifyCharacterLiteral position input
  case characterResult of
    CharacterLiteral nextPosition remaining ->
      scanNormal nextPosition remaining
    PromotedName ->
      scanNormal (advanceColumns 1 position) rest
scanNormal position input@(character : _)
  | isHaskellOperatorSymbol character =
      -- Consume the complete operator token. This keeps the dashes in an
      -- operator such as |-- from being mistaken for a line comment.
      let (operator, remaining) = span isHaskellOperatorSymbol input
          nextPosition = advanceText position operator
       in scanNormal nextPosition remaining
scanNormal position input@(character : _)
  | isHaskellIdentifierStart character =
      let (identifier, remaining) = span isHaskellIdentifierContinue input
          nextPosition = advanceText position identifier
       in scanNormal nextPosition remaining
scanNormal position input =
  let (nextPosition, remaining) = advanceOne position input
   in scanNormal nextPosition remaining

-- Haskell line comments have a small but important exception: a run of two or
-- more dashes followed by another operator symbol is itself an operator.
startsLineComment :: String -> Bool
startsLineComment ('-' : '-' : rest) =
  case dropWhile (== '-') rest of
    [] -> True
    next : _ -> not (isHaskellOperatorSymbol next)
startsLineComment _ = False

skipLineComment :: Position -> String -> (Position, String)
skipLineComment position [] = (position, [])
skipLineComment position input@(character : _)
  | isLineEnding character = advanceOne position input
  | otherwise =
      let (nextPosition, remaining) = advanceOne position input
       in skipLineComment nextPosition remaining

-- Skip a possibly nested block comment. Tracking nesting ensures pragma-looking
-- text inside the comment cannot be mistaken for an active pragma.
skipBlockComment
  :: Position
  -> Int
  -> Position
  -> String
  -> Either String (Position, String)
skipBlockComment openingPosition _ _ [] =
  Left (atPosition openingPosition "unterminated block comment")
skipBlockComment openingPosition depth position ('{' : '-' : rest) =
  skipBlockComment
    openingPosition
    (depth + 1)
    (advanceColumns 2 position)
    rest
skipBlockComment openingPosition depth position ('-' : '}' : rest)
  | depth == 1 = Right (advanceColumns 2 position, rest)
  | otherwise =
      skipBlockComment
        openingPosition
        (depth - 1)
        (advanceColumns 2 position)
        rest
skipBlockComment openingPosition depth position input =
  let (nextPosition, remaining) = advanceOne position input
   in skipBlockComment openingPosition depth nextPosition remaining

-- Collect one active pragma through its closing marker. Literal contents become
-- inert markers, and the reversed accumulator is restored before policy checks.
collectPragma
  :: Position
  -> Position
  -> String
  -> String
  -> Either String (String, Position, String)
collectPragma openingPosition _ _ [] =
  Left (atPosition openingPosition "unterminated pragma")
collectPragma _ position reversedBody ('#' : '-' : '}' : rest) =
  Right
    ( reverse reversedBody
    , advanceColumns 3 position
    , rest
    )
collectPragma _ position _ ('{' : '-' : _) =
  Left (atPosition position "nested comment or pragma inside a pragma")
collectPragma _ position _ ('-' : '}' : _) =
  Left (atPosition position "malformed pragma terminator")
collectPragma openingPosition position reversedBody input@('"' : _) = do
  (nextPosition, remaining) <- skipStringLiteral position input
  collectPragma openingPosition nextPosition ('"' : reversedBody) remaining
collectPragma openingPosition position reversedBody input@('\'' : rest) = do
  characterResult <- classifyCharacterLiteral position input
  case characterResult of
    CharacterLiteral nextPosition remaining ->
      collectPragma
        openingPosition
        nextPosition
        ('\'' : reversedBody)
        remaining
    PromotedName ->
      collectPragma
        openingPosition
        (advanceColumns 1 position)
        ('\'' : reversedBody)
        rest
collectPragma openingPosition position reversedBody input@(character : _)
  | isHaskellIdentifierStart character =
      let (identifier, remaining) = span isHaskellIdentifierContinue input
          nextPosition = advanceText position identifier
          nextBody = reverse identifier ++ reversedBody
       in collectPragma openingPosition nextPosition nextBody remaining
collectPragma openingPosition position reversedBody input@(character : _)
  | isLineEnding character =
      let (nextPosition, remaining) = advanceOne position input
       in collectPragma
            openingPosition
            nextPosition
            ('\n' : reversedBody)
            remaining
collectPragma openingPosition position reversedBody input@(character : _) =
  let (nextPosition, remaining) = advanceOne position input
   in collectPragma
        openingPosition
        nextPosition
        (character : reversedBody)
        remaining

skipStringLiteral :: Position -> String -> Either String (Position, String)
skipStringLiteral openingPosition ('"' : rest) =
  scanString openingPosition (advanceColumns 1 openingPosition) rest
skipStringLiteral position _ =
  Left (atPosition position "internal error while scanning a string literal")

-- Find the end of a string while validating escapes and string gaps, so text
-- that resembles a pragma inside the string remains inert.
scanString
  :: Position
  -> Position
  -> String
  -> Either String (Position, String)
scanString openingPosition _ [] =
  Left (atPosition openingPosition "unterminated string literal")
scanString _ position ('"' : rest) =
  Right (advanceColumns 1 position, rest)
scanString openingPosition position ('\\' : rest) =
  let positionAfterSlash = advanceColumns 1 position
   in case rest of
        [] -> Left (atPosition openingPosition "unterminated string literal")
        next : _
          | isSpace next -> do
              let (positionAfterSpace, afterSpace) =
                    consumeWhitespace positionAfterSlash rest
              case afterSpace of
                '\\' : afterGap ->
                  scanString
                    openingPosition
                    (advanceColumns 1 positionAfterSpace)
                    afterGap
                _ ->
                  Left (atPosition position "malformed string gap")
          | otherwise ->
              let (nextPosition, remaining) =
                    advanceOne positionAfterSlash rest
               in scanString openingPosition nextPosition remaining
scanString openingPosition position input@(character : _)
  | isLineEnding character =
      Left (atPosition openingPosition "unterminated string literal before newline")
  | otherwise =
      let (nextPosition, remaining) = advanceOne position input
       in scanString openingPosition nextPosition remaining

data CharacterResult
  = CharacterLiteral Position String
  | PromotedName

-- Decide whether a quote starts a character literal or belongs to a type-level
-- Haskell name, then return where scanning should resume.
classifyCharacterLiteral
  :: Position
  -> String
  -> Either String CharacterResult
classifyCharacterLiteral openingPosition ('\'' : rest) =
  case parseCharacterContents (advanceColumns 1 openingPosition) rest of
    Just (positionBeforeClose, '\'' : remaining) ->
      Right
        ( CharacterLiteral
            (advanceColumns 1 positionBeforeClose)
            remaining
        )
    _
      | startsPromotedName rest -> Right PromotedName
      | otherwise ->
          Left
            ( atPosition
                openingPosition
                "unterminated or malformed character literal"
            )
classifyCharacterLiteral position _ =
  Left (atPosition position "internal error while scanning a character literal")

-- Parse the one plain or escaped character allowed between character-literal
-- quotes, leaving the closing quote for the caller to verify.
parseCharacterContents :: Position -> String -> Maybe (Position, String)
parseCharacterContents _ [] = Nothing
parseCharacterContents _ (character : _)
  | character == '\'' || not (isPrint character) = Nothing
parseCharacterContents position ('\\' : rest) =
  parseCharacterEscape (advanceColumns 1 position) rest
parseCharacterContents position input =
  let (nextPosition, remaining) = advanceOne position input
   in Just (nextPosition, remaining)

-- Recognize Haskell's numeric, control, simple, and named character escapes so
-- the scanner stays synchronized with the source syntax.
parseCharacterEscape :: Position -> String -> Maybe (Position, String)
parseCharacterEscape _ [] = Nothing
parseCharacterEscape _ (character : _)
  | isLineEnding character || isSpace character = Nothing
parseCharacterEscape position input@(character : rest)
  | character == 'o' || character == 'O' =
      consumeRequiredDigits isOctalDigit (advanceColumns 1 position) rest
  | character == 'x' || character == 'X' =
      consumeRequiredDigits isHexadecimalDigit (advanceColumns 1 position) rest
  | isAsciiDigit character =
      let (digits, remaining) = span isAsciiDigit input
       in Just (advanceText position digits, remaining)
  | character == '^' =
      case rest of
        [] -> Nothing
        next : remaining
          | not (isControlEscapeCharacter next) -> Nothing
          | otherwise ->
              Just (advanceColumns 2 position, remaining)
  | character `elem` "\\\"'&" =
      Just (advanceColumns 1 position, rest)
  | character `elem` "abfnrtv" =
      Just (advanceColumns 1 position, rest)
  | isAsciiLetter character =
      let (name, remaining) = span isAsciiAlphaNumeric input
       in if name `elem` namedCharacterEscapes
            then Just (advanceText position name, remaining)
            else Nothing
  | otherwise = Nothing

consumeRequiredDigits
  :: (Char -> Bool)
  -> Position
  -> String
  -> Maybe (Position, String)
consumeRequiredDigits isDigit position input =
  let (digits, remaining) = span isDigit input
   in if null digits
        then Nothing
        else Just (advanceText position digits, remaining)

namedCharacterEscapes :: [String]
namedCharacterEscapes =
  [ "NUL", "SOH", "STX", "ETX", "EOT", "ENQ", "ACK", "BEL"
  , "BS", "HT", "LF", "VT", "FF", "CR", "SO", "SI", "DLE"
  , "DC1", "DC2", "DC3", "DC4", "NAK", "SYN", "ETB", "CAN"
  , "EM", "SUB", "ESC", "FS", "GS", "RS", "US", "SP", "DEL"
  ]

-- Recognize type-level forms such as 'Just, '[], and '(:), where the quote
-- belongs to the following name instead of starting a character literal.
startsPromotedName :: String -> Bool
startsPromotedName [] = False
startsPromotedName (character : _) =
  isUpperAscii character || character `elem` "([:"

-- Interpret a collected pragma: reject compiler-option injection, inspect
-- LANGUAGE extensions, and leave unrelated pragmas for GHC to validate.
checkPragma :: Position -> String -> Either String ()
checkPragma position body =
  case dropWhile isSpace body of
    [] -> Left (atPosition position "malformed pragma: missing pragma name")
    trimmed@(first : _)
      | not (isAsciiIdentifierStart first) ->
          Left (atPosition position "malformed pragma name")
      | otherwise ->
          let (name, pragmaArguments) = span isAsciiIdentifierContinue trimmed
              normalizedName = map toLower name
           in case normalizedName of
                "options_ghc" ->
                  Left (atPosition position "forbidden OPTIONS_GHC pragma")
                "options" ->
                  Left (atPosition position "forbidden OPTIONS pragma")
                "language" -> checkLanguagePragma position pragmaArguments
                _ -> Right ()

-- Parse a comma-separated LANGUAGE extension list and reject extensions that
-- can bypass the checker; GHC later decides whether allowed names are valid.
checkLanguagePragma :: Position -> String -> Either String ()
checkLanguagePragma position input =
  parseExtensions (dropWhile isSpace input)
  where
    parseExtensions [] =
      Left
        ( atPosition
            position
            "malformed LANGUAGE pragma: expected at least one extension"
        )
    parseExtensions remaining@(first : _)
      | not (isAsciiIdentifierStart first) = malformedLanguage
      | otherwise =
          let (extension, afterExtension) =
                span isAsciiIdentifierContinue remaining
              afterSpace = dropWhile isSpace afterExtension
           in if isForbiddenExtension extension
                then
                  Left
                    ( atPosition
                        position
                        ("forbidden LANGUAGE extension " ++ extension)
                    )
                else
                  case afterSpace of
                    [] -> Right ()
                    ',' : afterComma ->
                      case dropWhile isSpace afterComma of
                        [] -> malformedLanguage
                        next -> parseExtensions next
                    _ -> malformedLanguage

    malformedLanguage =
      Left
        ( atPosition
            position
            "malformed LANGUAGE pragma: expected a comma-separated list of ASCII identifiers"
        )

-- Block extensions that preprocess or rewrite source, run compile-time code,
-- weaken Safe Haskell, or let type errors survive compilation.
isForbiddenExtension :: String -> Bool
isForbiddenExtension extension =
  map toLower extension
    `elem`
      [ "cpp"
      , "unsafe"
      , "trustworthy"
      , "nosafe"
      , "defertypeerrors"
      , "deferredtypeerrors"
      , "defertypedholes"
      , "deferredtypedholes"
      , "deferoutofscopevariables"
      , "deferredoutofscopevariables"
      , "templatehaskell"
      , "templatehaskellquotes"
      , "quasiquotes"
      ]

consumeWhitespace :: Position -> String -> (Position, String)
consumeWhitespace position input@(character : _)
  | isSpace character =
      let (nextPosition, remaining) = advanceOne position input
       in consumeWhitespace nextPosition remaining
consumeWhitespace position input = (position, input)

-- Consume one source character while updating its diagnostic position, treating
-- Windows CRLF as one line ending.
advanceOne :: Position -> String -> (Position, String)
advanceOne (Position line _) ('\r' : '\n' : rest) =
  (Position (line + 1) 1, rest)
advanceOne (Position line _) ('\r' : rest) =
  (Position (line + 1) 1, rest)
advanceOne (Position line _) ('\n' : rest) =
  (Position (line + 1) 1, rest)
advanceOne (Position line column) (_ : rest) =
  (Position line (column + 1), rest)
advanceOne position [] = (position, [])

advanceText :: Position -> String -> Position
advanceText position [] = position
advanceText position input =
  let (nextPosition, remaining) = advanceOne position input
   in advanceText nextPosition remaining

advanceColumns :: Int -> Position -> Position
advanceColumns count (Position line column) =
  Position line (column + count)

atPosition :: Position -> String -> String
atPosition (Position line column) message =
  message
    ++ " at line "
    ++ show line
    ++ ", column "
    ++ show column

isLineEnding :: Char -> Bool
isLineEnding character = character == '\r' || character == '\n'

isHaskellIdentifierStart :: Char -> Bool
isHaskellIdentifierStart character =
  isLetter character || character == '_'

isHaskellIdentifierContinue :: Char -> Bool
isHaskellIdentifierContinue character =
  isAlphaNum character || character == '_' || character == '\''

-- Match ASCII and Unicode operator characters so dashes inside an operator are
-- not misread as the beginning of a source comment.
isHaskellOperatorSymbol :: Char -> Bool
isHaskellOperatorSymbol character =
  character `elem` "!#$%&*+./<=>?@\\^|-~:"
    || isSymbol character
    || (ord character > 127 && isPunctuation character)

isAsciiIdentifierStart :: Char -> Bool
isAsciiIdentifierStart = isAsciiLetter

isAsciiIdentifierContinue :: Char -> Bool
isAsciiIdentifierContinue character =
  isAsciiLetter character || isAsciiDigit character || character == '_'

isAsciiLetter :: Char -> Bool
isAsciiLetter character =
  ('A' <= character && character <= 'Z')
    || ('a' <= character && character <= 'z')

isUpperAscii :: Char -> Bool
isUpperAscii character = 'A' <= character && character <= 'Z'

isAsciiDigit :: Char -> Bool
isAsciiDigit character = '0' <= character && character <= '9'

isAsciiAlphaNumeric :: Char -> Bool
isAsciiAlphaNumeric character =
  isAsciiLetter character || isAsciiDigit character

-- Accept the ASCII character range Haskell permits after the `\^` control-code
-- escape prefix in a character literal.
isControlEscapeCharacter :: Char -> Bool
isControlEscapeCharacter character = '@' <= character && character <= '_'

isOctalDigit :: Char -> Bool
isOctalDigit character = '0' <= character && character <= '7'

isHexadecimalDigit :: Char -> Bool
isHexadecimalDigit character =
  isAsciiDigit character
    || ('A' <= character && character <= 'F')
    || ('a' <= character && character <= 'f')
