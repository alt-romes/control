-- | Kanjideck's position in the App Store search results for each term and
-- country, as the iTunes Search API gives them, and in the top paid charts.
-- Records them every hour to a CSV history, keeping each day's latest, and
-- serves a page with the latest ranks, the day's before, and the last month's.
module Main (main) where

import Control.Concurrent (forkIO, threadDelay)
import Control.Exception (SomeException, try)
import Control.Monad (forever, join)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson (FromJSON (..), withObject, (.!=), (.:), (.:?))
import qualified Data.ByteString.Lazy as LBS
import Data.List (elemIndex, groupBy)
import qualified Data.Map as Map
import Data.Function (on)
import Data.Maybe (catMaybes, isJust, mapMaybe)
import qualified Data.Set as Set
import qualified Data.Text as T
import Data.Text.Encoding (encodeUtf8)
import Data.Time (Day, addDays, getCurrentTime, utctDay)
import GHC.Generics (Generic)
import Network.HTTP.Simple (getResponseBody, httpJSON, parseRequest_, setRequestQueryString)
import Network.Wai.Handler.Warp (run)
import Servant
import System.Directory (doesFileExist, renameFile)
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

-- | Today's ranks, replacing those recorded earlier today.
record :: FilePath -> IO ()
record history = do
  today <- show . utctDay <$> getCurrentTime
  rows <- filter ((/= today) . (.date)) <$> readHistory history
  new <- sequence [Row today c t <$> rankIn c <* threadDelay 2_000_000 | c <- countries, (t, rankIn) <- rankings]
  writeFile (history <> ".new") (unlines ("date,country,term,rank" : [r.date <> "," <> r.country <> "," <> r.term <> "," <> maybe "" show r.rank | r <- rows <> new]))
  renameFile (history <> ".new") history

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
  , "<style>body{font-family:system-ui;margin:2em}th,td{padding:.3em .8em;text-align:right}th:first-child{text-align:left}small{color:gray}svg{display:block;margin-left:auto}</style>"
  , "<h1>Kanjideck ranks</h1><p>App Store search (top 200) and top paid charts (top 100), on ", concat (take 1 dates), ", and over the last month</p>"
  , "<table><tr><th></th>", concat ["<th>" <> c <> "</th>" | c <- countries], "</tr>"
  , concat ["<tr><th>" <> t <> "</th>" <> concat ["<td>" <> cell c t <> "</td>" | c <- countries] <> "</tr>" | (t, _) <- rankings]
  , "</table>"
  ]
  where
    ranks = Map.fromList [((r.date, r.country, r.term), r.rank) | r <- rows]
    dates = Set.toDescList (Set.fromList (map (.date) rows))
    month = case dates of
      d : _ | Just end <- readMaybe @Day d -> [show (addDays (-n) end) | n <- [29, 28 .. 0]]
      _ -> []
    cell c t = case dates of
      d : ds -> showRank (at d) <> concat [" <small>was " <> showRank (at p) <> "</small>" | p <- take 1 ds, at p /= at d] <> sparkline (map at month)
      [] -> ""
      where
        at d = join (Map.lookup (d, c, t) ranks)

-- | A day's rank per point, best at the top, broken where unranked.
sparkline :: [Maybe Int] -> String
sparkline rs = concat
  [ "<svg width=90 height=24 fill=none stroke=steelblue>"
  , concat ["<polyline points='" <> unwords [point i r | (i, Just r) <- seg] <> "'/>" | seg <- runs]
  , concat ["<circle r=1 fill=steelblue cx=" <> show (x i) <> " cy=" <> show (y r) <> " />" | (i, Just r) <- zip [0 :: Int ..] rs]
  , "</svg>"
  ]
  where
    runs = filter (all (isJust . snd)) (groupBy ((==) `on` (isJust . snd)) (zip [0 :: Int ..] rs))
    present = catMaybes rs
    (lo, hi) = (minimum present, maximum present)
    x i = 3 * i
    y r = if hi == lo then 12 else 2 + 20 * (r - lo) `div` (hi - lo)
    point i r = show (x i) <> "," <> show (y r)

showRank :: Maybe Int -> String
showRank = maybe "-" show
