module Main (main) where

import System.Environment (lookupEnv)

main :: IO ()
main = do
  sentinel <- lookupEnv "OSGT_HOOK_SENTINEL"
  case sentinel of
    Nothing -> ioError (userError "OSGT_HOOK_SENTINEL is not set")
    Just path -> writeFile path "forbidden compiler hook was executed\n"
