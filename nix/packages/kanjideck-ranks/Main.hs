-- | Kanjideck's position in the App Store search results for each term and
-- country, as the iTunes Search API gives them, and in the top paid charts.
-- Records them once a day to a CSV history and serves a page with the latest
-- ranks and the day's before.
module Main (main) where

import Control.Concurrent (forkIO, threadDelay)
import Control.Exception (SomeException, try)
import Control.Monad (forever, join, when)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson (FromJSON (..), withObject, (.!=), (.:), (.:?))
import qualified Data.ByteString.Lazy as LBS
import Data.List (elemIndex)
import qualified Data.Map as Map
import Data.Maybe (mapMaybe)
import qualified Data.Set as Set
import qualified Data.Text as T
import Data.Text.Encoding (encodeUtf8)
import Data.Time (getCurrentTime, utctDay)
import GHC.Generics (Generic)
import Network.HTTP.Simple (getResponseBody, httpJSON, parseRequest_, setRequestQueryString)
import Network.Wai.Handler.Warp (run)
import Servant
import System.Directory (doesFileExist)
import System.Environment (getArgs)
import System.IO (hPutStrLn, readFile', stderr)
import Text.Read (readMaybe)

kanjideck :: Int
kanjideck = 6810836597

-- | What to rank Kanjideck in, by name, given the country.
rankings :: [(String, String -> IO (Maybe Int))]
rankings =
  [(t, search t) | t <- ["kanji", "kanji deck", "kanji cards", "kanji flashcards", "learn kanji", "japanese kanji"]]
    ++ [("top paid", chart ""), ("top paid education", chart "genre=6017/")]

countries :: [String]
countries = ["us", "gb", "ca", "au", "jp", "pt"]

data Row = Row {date :: String, country :: String, term :: String, rank :: Maybe Int}

data HTML

instance Accept HTML where
  contentType _ = "text/html;charset=utf-8"

instance MimeRender HTML String where
  mimeRender _ = LBS.fromStrict . encodeUtf8 . T.pack

main :: IO ()
main = do
  [port, history] <- getArgs
  _ <- forkIO $ forever do
    either (hPutStrLn stderr . show @SomeException) pure =<< try (record history)
    threadDelay 3_600_000_000
  run (read port) (serve (Proxy @(Get '[HTML] String)) (liftIO (page <$> readHistory history)))

-- | Today's ranks not yet recorded.
record :: FilePath -> IO ()
record history = do
  today <- show . utctDay <$> getCurrentTime
  rows <- readHistory history
  let recorded = Set.fromList [(r.date, r.country, r.term) | r <- rows]
  new <- sequence
    [ Row today c t <$> rankIn c <* threadDelay 2_000_000
    | c <- countries, (t, rankIn) <- rankings, Set.notMember (today, c, t) recorded ]
  when (null rows) $ writeFile history "date,country,term,rank\n"
  appendFile history (unlines [r.date <> "," <> r.country <> "," <> r.term <> "," <> maybe "" show r.rank | r <- new])

newtype Results = Results {results :: [App]}
  deriving (Generic, FromJSON)

newtype App = App {trackId :: Int}
  deriving (Generic, FromJSON)

-- | Kanjideck's 1-based position among the top 200 search results.
search :: String -> String -> IO (Maybe Int)
search t c = do
  let query = [("term", t), ("country", c), ("entity", "software"), ("limit", "200")]
  r :: Results <- getResponseBody <$> httpJSON (setRequestQueryString [(k, Just (encodeUtf8 (T.pack v))) | (k, v) <- query] "https://itunes.apple.com/search")
  pure (position (map (.trackId) r.results))

newtype Chart = Chart [Int]

instance FromJSON Chart where
  parseJSON = withObject "chart" \o -> do
    entries <- o .: "feed" >>= \f -> f .:? "entry" .!= []
    Chart <$> mapM (\e -> e .: "id" >>= (.: "attributes") >>= (.: "im:id") >>= maybe (fail "im:id") pure . readMaybe) entries

-- | Kanjideck's 1-based position in a top paid chart, of the top 100.
chart :: String -> String -> IO (Maybe Int)
chart genre c = do
  Chart ids <- getResponseBody <$> httpJSON (parseRequest_ ("https://itunes.apple.com/" <> c <> "/rss/toppaidapplications/limit=200/" <> genre <> "json"))
  pure (position ids)

position :: [Int] -> Maybe Int
position = fmap (+ 1) . elemIndex kanjideck

readHistory :: FilePath -> IO [Row]
readHistory history = do
  exists <- doesFileExist history
  if exists then mapMaybe row . drop 1 . lines <$> readFile' history else pure []
  where
    row l = case map T.unpack (T.splitOn "," (T.pack l)) of
      [d, c, t, r] -> Just (Row d c t (readMaybe r))
      _ -> Nothing

page :: [Row] -> String
page rows = concat
  [ "<!doctype html><meta charset=utf-8><title>Kanjideck ranks</title>"
  , "<style>body{font-family:system-ui;margin:2em}th,td{padding:.3em .8em;text-align:right}th:first-child{text-align:left}small{color:gray}</style>"
  , "<h1>Kanjideck ranks</h1><p>App Store search (top 200) and top paid charts (top 100), on ", concat (take 1 dates), "</p>"
  , "<table><tr><th></th>", concat ["<th>" <> c <> "</th>" | c <- countries], "</tr>"
  , concat ["<tr><th>" <> t <> "</th>" <> concat ["<td>" <> cell c t <> "</td>" | c <- countries] <> "</tr>" | (t, _) <- rankings]
  , "</table>"
  ]
  where
    ranks = Map.fromList [((r.date, r.country, r.term), r.rank) | r <- rows]
    dates = Set.toDescList (Set.fromList (map (.date) rows))
    cell c t = case dates of
      d : ds -> showRank (on d) <> concat [" <small>was " <> showRank (on p) <> "</small>" | p <- take 1 ds, on p /= on d]
      [] -> ""
      where
        on d = join (Map.lookup (d, c, t) ranks)

showRank :: Maybe Int -> String
showRank = maybe "-" show
