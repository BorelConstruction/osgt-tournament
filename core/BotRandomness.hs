module BotRandomness
  ( BotGenerator
  , seedBotGenerator
  , sampleBotUniform
  ) where

import qualified Crypto.Cipher.ChaCha as ChaCha
import Data.Bits ((.|.), shiftL)
import qualified Data.ByteString as ByteString
import Data.ByteString (ByteString)
import Data.Word (Word64)
import TournamentSeeds (BotSeed, botSeedBytes)
import UniformSampling (sampleUniformWith)

-- | Keeps track of the random values used by one bot run. Submitted code
-- cannot inspect this value. It has no 'Eq' or 'Show' instance, which helps
-- prevent repository code from comparing it or writing it to a log by mistake.
newtype BotGenerator = BotGenerator ChaCha.State

seedBotGenerator :: BotSeed -> BotGenerator
seedBotGenerator seed =
  BotGenerator
    (ChaCha.initialize chaChaRounds (botSeedBytes seed) chaChaNonce)

sampleBotUniform
  :: Integer
  -> BotGenerator
  -> (Integer, BotGenerator)
sampleBotUniform = sampleUniformWith nextBotWord

nextBotWord :: BotGenerator -> (Word64, BotGenerator)
nextBotWord (BotGenerator state) =
  let (bytes, nextState) =
        ChaCha.generate state 8 :: (ByteString, ChaCha.State)
      word = decodeWord64BigEndian bytes
   in word `seq` (word, BotGenerator nextState)

decodeWord64BigEndian :: ByteString -> Word64
decodeWord64BigEndian =
  ByteString.foldl'
    (\value byte -> (value `shiftL` 8) .|. fromIntegral byte)
    0

-- ChaCha requires a key and a nonce. Each bot and match gets a different
-- secret key, so every generator may safely use the same all-zero nonce. An
-- eight-byte nonce makes this library use the original ChaCha format, whose
-- counter is also eight bytes.
chaChaNonce :: ByteString
chaChaNonce = ByteString.replicate 8 0

chaChaRounds :: Int
chaChaRounds = 20
