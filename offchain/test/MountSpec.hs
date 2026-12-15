{- |
The wallet tree mounted in the tip board, observed from outside.

Every check here runs the programs, never their source: @TIP_BOARD@ names
the tip board, @CWT@ the @cwt@ built from the same pin. The set of wallet
commands is read from the library's own parser, not listed here. Every
expected value is obtained by running @cwt@ or calling the library; none is
typed in.
-}
module MountSpec (spec) where

import Cardano.Wallet.Tools.Wallet
    ( WalletMount (..)
    , defaultWalletMount
    , walletParser
    , walletSummary
    )
import Cardano.Wallet.Tools.Wallet.Docs (walletDocs)
import Control.Monad (forM_)
import Data.Char (isSpace)
import Data.List (dropWhileEnd, isInfixOf, isPrefixOf)
import Data.Maybe (fromMaybe)
import Data.Text.IO qualified as Text.IO
import OptEnvConf.Doc
    ( AnyDocs (..)
    , CommandDoc (..)
    , SetDoc
    , parserDocs
    )
import System.Directory
    ( doesFileExist
    , removeDirectoryRecursive
    )
import System.Environment (lookupEnv)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.Process
    ( CreateProcess (..)
    , proc
    , readCreateProcessWithExitCode
    , readProcess
    )
import Test.Hspec

-- | What a program did: its status and what it wrote.
data Run = Run
    { runExit :: ExitCode
    , runOut :: String
    , runErr :: String
    }
    deriving stock (Eq, Show)

-- | The mount of the tip board: how its users invoke the wallet tree.
mount :: WalletMount
mount = defaultWalletMount{mountInvocation = "tip-board wallet"}

-- | Every command of the tree, by the words that name it.
tree :: [[String]]
tree = map fst (commandsOf [] (parserDocs (walletParser mount)))

commandsOf
    :: [String]
    -> AnyDocs (Maybe SetDoc)
    -> [([String], CommandDoc (Maybe SetDoc))]
commandsOf path = \case
    AnyDocsCommands _ cs ->
        concat
            [ (path', c) : commandsOf path' (commandDocs c)
            | c <- cs
            , let path' = path <> [commandDocArgument c]
            ]
    AnyDocsAnd ds -> concatMap (commandsOf path) ds
    AnyDocsOr ds -> concatMap (commandsOf path) ds
    AnyDocsSingle _ -> []

{- | Run the program that an environment variable names, in a scratch
directory standing for the home of the user, with the variables given and
no other variable of the wallet.
-}
execute :: String -> [(String, String)] -> [String] -> IO Run
execute variable extra args = do
    named <- lookupEnv variable
    exe <-
        maybe
            ( fail
                ( variable
                    <> " is not set: TIP_BOARD names the tip board and CWT the cwt of the same pin"
                )
            )
            pure
            named
    path <- fromMaybe "" <$> lookupEnv "PATH"
    withScratch $ \home -> do
        (code, out, err) <-
            readCreateProcessWithExitCode
                ( (proc exe args)
                    { env =
                        Just
                            ( [ ("PATH", path)
                              , ("HOME", home)
                              , ("XDG_CONFIG_HOME", home)
                              ]
                                <> extra
                            )
                    }
                )
                ""
        pure (Run code out err)

tipBoard :: [String] -> IO Run
tipBoard = execute "TIP_BOARD" []

cwt :: [String] -> IO Run
cwt = execute "CWT" []

withScratch :: (FilePath -> IO a) -> IO a
withScratch body = do
    directory <- takeWhile (/= '\n') <$> readProcess "mktemp" ["-d"] ""
    result <- body directory
    removeDirectoryRecursive directory
    pure result

-- | The text with every occurrence of a word replaced.
replaceAll :: String -> String -> String -> String
replaceAll needle replacement = go
  where
    go [] = []
    go text@(c : rest)
        | needle `isPrefixOf` text =
            replacement <> go (drop (length needle) text)
        | otherwise = c : go rest

-- | How the library pads its tables follows the width of the prefix.
settled :: String -> String
settled = unlines . map (dropWhileEnd isSpace) . lines

-- | A program's overview as the root page of a mounted tree has it.
withoutVersionRow :: String -> String
withoutVersionRow = unlines . go . lines
  where
    go (row : _ : "" : rest)
        | "Output version information" `isInfixOf` row = go rest
    go (l : rest) = l : go rest
    go [] = []

-- | The directory that holds the repository's files, from where the specs run.
repositoryFile :: FilePath -> IO FilePath
repositoryFile relative = do
    here <- doesFileExist ".release-please-manifest.json"
    pure (if here then relative else ".." </> relative)

-- | The commands a page lists under its available commands.
commandsListed :: String -> [String]
commandsListed page =
    [ word
    | l <- takeWhile (not . null . dropWhile isSpace) (drop 1 listed)
    , "  " `isPrefixOf` l
    , not (" " `isPrefixOf` drop 2 l)
    , word <- take 1 (words l)
    ]
  where
    listed = dropWhile (not . isPrefixOf "Available commands") (lines page)

{- | The settings of a page that have no description: a setting is a block
between blank lines that holds an option, an argument or a switch, and a
described one opens with prose.
-}
undescribed :: String -> [String]
undescribed page =
    [ unwords (take 2 block)
    | block <- blocks (lines page)
    , any isSetting block
    , not (opensWithProse block)
    ]
  where
    blocks ls = case break (all isSpace) ls of
        (b, []) -> [b | not (null b)]
        (b, _ : rest) -> [b | not (null b)] <> blocks rest
    marks = ["option:", "argument:", "switch:"]
    notProse = marks <> ["env:", "config:", "example:", "default:"]
    isSetting l = any (`isPrefixOf` dropWhile isSpace l) marks
    opensWithProse (l : _) = not (any (`isPrefixOf` dropWhile isSpace l) notProse)
    opensWithProse [] = False

-- | How many settings a page shows.
settingsOf :: String -> Int
settingsOf page =
    length
        [ ()
        | l <- lines page
        , any
            (`isPrefixOf` dropWhile isSpace l)
            ["option:", "argument:", "switch:"]
        ]

spec :: Spec
spec = do
    describe "the wallet tree under tip-board wallet" $ do
        it "is read from the library's own parser" $
            length tree `shouldSatisfy` (> 1)
        forM_ ([] : tree) $ \path ->
            it
                ( "prints the page of "
                    <> unwords ("wallet" : path)
                    <> " as cwt prints it"
                )
                $ do
                    ours <- tipBoard (["wallet"] <> path <> ["--help"])
                    theirs <- cwt (path <> ["--help"])
                    runExit ours `shouldBe` ExitSuccess
                    runExit theirs `shouldBe` ExitSuccess
                    runErr ours `shouldBe` ""
                    settled (asCwt (runOut ours))
                        `shouldBe` settled (pageOf path (runOut theirs))
        forM_ unreadable $ \args ->
            it ("refuses " <> unwords ("wallet" : args) <> " as cwt refuses it") $ do
                ours <- tipBoard ("wallet" : args)
                theirs <- cwt args
                runExit theirs `shouldSatisfy` (/= ExitSuccess)
                runExit ours `shouldBe` runExit theirs
                settled (asCwt (runOut ours)) `shouldBe` settled (runOut theirs)
                settled (asCwt (runErr ours)) `shouldBe` settled (runErr theirs)

    describe "a command the tip board does not have" $ do
        it "refuses tip-board submit as it refuses any unknown command" $ do
            ours <- tipBoard ["submit", "bundle.json", "--witnesses", "w"]
            other <-
                tipBoard ["no-such-command", "bundle.json", "--witnesses", "w"]
            runExit ours `shouldBe` ExitFailure 1
            runExit ours `shouldBe` runExit other
            runOut ours `shouldBe` ""
            replaceAll "submit" "no-such-command" (runErr ours)
                `shouldBe` runErr other
            runErr ours `shouldSatisfy` isInfixOf "submit"
        it "no longer lists submit among its commands and lists wallet" $ do
            overview <- tipBoard ["--help"]
            commandsListed (runOut overview) `shouldSatisfy` notElem "submit"
            commandsListed (runOut overview) `shouldSatisfy` elem "wallet"

    describe "the board's command lines keep their outcomes" $ do
        it "refuses a post with no output" $ do
            refused <-
                tipBoard
                    [ "post"
                    , "--koios-url"
                    , "u"
                    , "--network-magic"
                    , "1"
                    , "--fee"
                    , "1"
                    , "--about"
                    , "x"
                    , "--donation"
                    , "1"
                    , "--wallet-address"
                    , "a"
                    , "--bundle"
                    , "b"
                    ]
            runExit refused `shouldBe` ExitFailure 1
            runErr refused `shouldSatisfy` isInfixOf "--output"

    describe "the shared provider settings reach the board's commands" $ do
        let unreachable = "http://127.0.0.1:1/api/v1"
            asked = ["read", "--fee", "1000000", "--about", "EAnything"]
            byFlags =
                tipBoard
                    (asked <> ["--koios-url", unreachable, "--network-magic", "42"])
            withSettingsFile body =
                withScratch $ \directory -> do
                    let file = directory </> "wallet.yaml"
                    writeFile
                        file
                        ("koios-url: " <> unreachable <> "\nnetwork-magic: 42\n")
                    body file
        it "gives the variables what the flags give" $ do
            viaFlags <- byFlags
            viaVariables <-
                execute
                    "TIP_BOARD"
                    [("CWT_KOIOS_URL", unreachable), ("CWT_NETWORK_MAGIC", "42")]
                    asked
            viaVariables `shouldBe` viaFlags
            runErr viaFlags `shouldSatisfy` (not . isInfixOf "Missing")
        it "gives a key of the wallet configuration file what the flags give" $ do
            viaFlags <- byFlags
            viaFile <-
                withSettingsFile $ \file ->
                    tipBoard (asked <> ["--wallet-config", file])
            viaFile `shouldBe` viaFlags
        it "reads the file the variable names as it reads the flag" $ do
            viaFlags <- byFlags
            viaFile <-
                withSettingsFile $ \file ->
                    execute "TIP_BOARD" [("CWT_CONFIG_FILE", file)] asked
            viaFile `shouldBe` viaFlags

    describe "the help of the board's own commands" $ do
        it
            "shows an overview that fits a screen and lists the wallet tree by its summary"
            $ do
                overview <- tipBoard ["--help"]
                runExit overview `shouldBe` ExitSuccess
                length (lines (runOut overview)) `shouldSatisfy` (<= 40)
                runOut overview `shouldSatisfy` isInfixOf walletSummary
                matchesSnapshot "overview" (runOut overview)
        it
            "has a page for every command it lists, with a description on every setting"
            $ do
                overview <- tipBoard ["--help"]
                let listed = filter (/= "wallet") (commandsListed (runOut overview))
                listed `shouldSatisfy` (not . null)
                forM_ listed $ \name -> do
                    page <- tipBoard [name, "--help"]
                    runExit page `shouldBe` ExitSuccess
                    settingsOf (runOut page) `shouldSatisfy` (> 0)
                    undescribed (runOut page) `shouldBe` []
                    matchesSnapshot name (runOut page)
        it "shows the output a post needs as required, not optional" $ do
            page <- tipBoard ["post", "--help"]
            let usage = concat (take 1 (lines (runOut page)))
            usage `shouldSatisfy` isInfixOf " --output ADDRESS=FILE "
            usage `shouldSatisfy` (not . isInfixOf "[--output")
        it "takes no key, key file or passphrase on any of them" $ do
            overview <- tipBoard ["--help"]
            forM_ (filter (/= "wallet") (commandsListed (runOut overview))) $ \name -> do
                page <- tipBoard [name, "--help"]
                forM_
                    ["skey", "passphrase", "signing-key", "--key", "--vault", "mnemonic"]
                    $ \word ->
                        runOut page `shouldSatisfy` (not . isInfixOf word)
        it "finds a setting with no description, so the check can fail" $ do
            undescribed "Available settings:\n\n  option: --x X\n  env: Y\n"
                `shouldSatisfy` (not . null)
            undescribed
                "Available settings:\n\n  Says what it is\n  option: --x X\n"
                `shouldBe` []
            settingsOf "  option: --x X\n" `shouldBe` 1

    describe "the documentation" $ do
        it
            "docs/wallet.md is the page the library renders for tip-board wallet"
            $ do
                file <- repositoryFile "docs/wallet.md"
                committed <- Text.IO.readFile file
                committed `shouldBe` walletDocs "tip-board wallet"
        it "lists the wallet page in the site navigation" $ do
            file <- repositoryFile "mkdocs.yml"
            site <- readFile file
            site `shouldSatisfy` isInfixOf "wallet.md"
        forM_ ["docs/command-line.md", "docs/preprod-run.md"] $ \page ->
            it
                ( page
                    <> " names no invocation of a program the tip board no longer needs"
                )
                $ do
                    file <- repositoryFile page
                    text <- readFile file
                    forM_ ["singular wallet sign", "singular submit", "tip-board submit"] $ \old ->
                        text `shouldSatisfy` (not . isInfixOf old)
        it "docs/command-line.md signs and submits with tip-board wallet" $ do
            file <- repositoryFile "docs/command-line.md"
            text <- readFile file
            text `shouldSatisfy` isInfixOf "tip-board wallet sign"
            text `shouldSatisfy` isInfixOf "tip-board wallet submit"
  where
    asCwt = replaceAll "tip-board wallet" "cwt"
    pageOf path
        | null path = withoutVersionRow
        | otherwise = id
    unreadable =
        [ ["sael"]
        , ["bundle", "chek"]
        , ["seal"]
        , ["create"]
        , ["address"]
        , ["sign"]
        , ["submit"]
        , ["send"]
        , ["create", "--bogus"]
        ]

{- | A page equals the snapshot checked in for it, where the version the
program states stands as @\@VERSION\@@; a page without a snapshot is a page
nobody has looked at. The version is the one the program reports, so a
release changes no snapshot; the release itself is checked on the packaged
program.
-}
matchesSnapshot :: String -> String -> IO ()
matchesSnapshot name page = do
    file <- repositoryFile ("offchain/test/help" </> name <> ".txt")
    present <- doesFileExist file
    if present
        then do
            version <- tipBoard ["--version"]
            runExit version `shouldBe` ExitSuccess
            stated <- case words (runOut version) of
                [_, v] -> pure v
                _ -> fail ("--version stated no single version: " <> runOut version)
            snapshot <- readFile file
            replaceAll "@VERSION@" stated snapshot `shouldBe` page
        else expectationFailure ("no snapshot " <> file)
