{-# LANGUAGE GADTs #-}

-- | Independent checks for ordinary nominal protocol construction and explicit
-- driver registration. No application algorithm is implemented by this harness.
module Main (main) where

import qualified Control.Exception as Exception
import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.Map.Strict as Map
import qualified Data.List as List
import qualified Data.UUID.Types as UUID
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Next.IO as Effects
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Probe as Probe
import qualified Exfol.Next.Syntax as Syntax
import qualified System.Directory as Directory
import qualified System.IO as IO
import qualified System.Exit as Exit
import qualified System.Process as Process
import Test.Hspec (hspec, describe, it, shouldBe, shouldSatisfy)

main :: IO ()
main = hspec $ do
  describe "local annotation traversal" $
    it "reports unexecuted annotations inside local declarations and bodies" $ do
      program <- either (fail . show) pure (Parser.parseProgram "local-annotations"
        "main=let{@debug.inner x=3;}in (@debug.body x);")
      plan <- either fail pure (Effects.prepare program)
      Effects.unexecutedAnnotations plan `shouldBe` ["@debug.inner", "@debug.body"]
  describe "ordinary nominal I/O request construction" $ do
    it "shares symbol identity through two ordinary imports and aliases" $ do
      plan <- prepared "App = module Application { A = import Standard.IO; B = import Standard.IO; same = {A.writeTag => \"shared\"}(B.writeTag); main = A.write(same)(B.done); }; main = App.main;"
      fmap Effects.output (Effects.simulate Effects.emptyWorld plan) `shouldBe` Right "shared"
    it "different new declarations are unequal without relying on their spelling" $ do
      plan <- prepared "App = module Application { IO = import Standard.IO; a = new; b = new; different = \"distinct\" : not ({a => {}}(b)); main = IO.write(different)(IO.done); }; main = App.main;"
      fmap Effects.output (Effects.simulate Effects.emptyWorld plan) `shouldBe` Right "distinct"
    it "constructs a plain request that can be inspected by ordinary relation matching" $ do
      plan <- prepared "App = module Application { IO = import Standard.IO; request = IO.write(\"payload\")(IO.done); inspect = (IO.writeTag, ?text, ?continuation) => text; main = IO.write(inspect(request))(IO.done); }; main = App.main;"
      fmap Effects.output (Effects.simulate Effects.emptyWorld plan) `shouldBe` Right "payload"
    it "does not write a real file during preparation or simulation" $
      withAbsentPath $ \path -> do
        plan <- prepared ("App = module Application { IO = import Standard.IO; main = IO.writeFile(" ++ Syntax.renderExpression (Syntax.Text path) ++ ")(\"text\")(IO.done); }; main = App.main;")
        Directory.doesPathExist path >>= (`shouldBe` False)
        fmap (Map.lookup path . Effects.files) (Effects.simulate Effects.emptyWorld plan) `shouldBe` Right (Just "text")
        Directory.doesPathExist path >>= (`shouldBe` False)
    it "reconstructs nominal requests with references in the extraction scope" $ do
      library <- readFile "library/next/io.exfol"
      let source = library ++ "\nApp = module Application { IO = import Standard.IO; request = IO.write(\"payload\")(IO.done); };"
          probe query = State.evalState (Probe.probeWith Fresh.fromList "nominal-source" source query)
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..100]]
      representation <- case probe "App.request" of
        Probe.Success [Probe.Reusable expression] -> pure expression
        other -> fail ("required nominal request source; got " ++ show other)
      probe representation `shouldBe` Probe.Success [Probe.Reusable representation]
      probe ("((App.IO.writeTag, ?text, ?following) => text)(" ++ representation ++ ")")
        `shouldBe` Probe.Success [Probe.Reusable "\"payload\""]
    mapM_ (\key -> it ("round trips nominal references through string key " ++ show key) $ do
      let literal = Syntax.renderExpression (Syntax.Text key)
          source = "fooProof = {" ++ literal ++ " => new};"
          probe query = State.evalState
            (Probe.probeWith Fresh.fromList "string-key-reference" source query)
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
      representation <- case probe "fooProof" of
        Probe.Success [Probe.Reusable expression] -> pure expression
        other -> fail ("expected reusable nominal relation; got " ++ show other)
      case Parser.parseExpression "reconstructed-string-key" representation of
        Left problem -> fail (show problem)
        Right _ -> pure ()
      probe representation `shouldBe` Probe.Success [Probe.Reusable representation]
      probe ("({fooProof => 7})(" ++ representation ++ ")")
        `shouldBe` Probe.Success [Probe.Reusable "7"])
      ["proof of foo", "module", "new", "a.b", "quote\"slash\\", "", "é"]
    it "rejects repeated identities from an injected provider without retrying" $ do
      program <- linked "main = Standard.IO.done;"
      let result = State.evalState (Effects.prepareRegisteredWith Fresh.rotating Effects.standardIORegistry program) [UUID.nil]
      fmap (const ()) result `shouldSatisfy` leftContaining "repeated"
    it "accepts a resolved request after a required logical refinement" $ do
      plan <- prepared "x=free; required={1=>{}}(x); main=Standard.IO.done;"
      fmap Effects.output (Effects.simulate Effects.emptyWorld plan) `shouldBe` Right ""
    it "retains an independent main after another binding becomes contradictory" $ do
      plan <- prepared "x=free; first={1=>{}}(x); second={2=>{}}(x); main=Standard.IO.write(\"once\")(Standard.IO.done);"
      fmap Effects.output (Effects.simulate Effects.emptyWorld plan) `shouldBe` Right "once"
    it "prunes a saved dependent main before the driver can execute it" $ do
      program <- linked "x=free; main=Standard.IO.write(\"must not run\")(Standard.IO.done):({1=>{}})(x); contradiction={2=>{}}(x);"
      fmap (const ()) (prepareWith Effects.standardIORegistry program)
        `shouldSatisfy` leftContaining "no request or result"
    it "rejects an unresolved logical main at the strict driver boundary" $ do
      program <- linked "main=free;"
      fmap (const ()) (prepareWith Effects.standardIORegistry program) `shouldSatisfy` isLeft
  describe "canonical literal equality preserves nominal effects" $ do
    it "compares allocation-bearing bodies without allocating" $
      noSpeculativeAllocation "f=?x=>new;g=?y=>new;registry={f=>7};" "registry(g)"
    it "compares guarded parameter introductions without executing allocation-bearing bodies" $
      noSpeculativeAllocation "eq=(?a,a)=>{};f=(?x:eq(?y,x))=>new;g=(?p:eq(?q,p))=>new;registry={f=>7};" "registry(g)"
    it "allocates a guarded result only when its call succeeds" $ do
      let source = "eq=(?a,a)=>{};f=(?x:eq(?y,3):eq(x,y))=>new;"
      success <- either fail pure (probeAllocation source "f(3)")
      length (fst success) `shouldBe` 1
      length (snd success) `shouldBe` 9
      failure <- either fail pure (probeAllocation source "f(5)")
      length (fst failure) `shouldBe` 0
      length (snd failure) `shouldBe` 10
    it "compares direct builtin references with captured aliases without executing bodies" $
      noSpeculativeAllocation "ret=Rec.return;f=?x=>Rec.return(new);g=?y=>ret(new);registry={f=>7};" "registry(g)"
    mapM_ (\(secondSeed, expected) ->
      it ("preserves canonical request alternatives with second seed " ++ secondSeed) $ do
        let source = "machine={\"entry\"=>?seed=>Rec.or({Rec.bind(Rec.return(0))(?x=>Rec.return(new));Rec.bind(Rec.return(" ++ secondSeed ++ "))(?y=>Rec.return(new))})};"
        result <- either fail pure (probeAllocation source "Rec.run(machine)(\"entry\")(0)")
        length (fst result) `shouldBe` expected
        length (snd result) `shouldBe` (10 - expected)) [("0",1),("1",2)]
    it "deduplicates ambiguous requests without discarding distinct siblings" $ do
      let source = "machine={\"entry\"=>?seed=>Rec.or({Rec.bind(Rec.return(0))(?x=>Rec.return(new));Rec.bind(Rec.return(0))(?y=>Rec.return(new));Rec.bind(Rec.return(1))(?z=>Rec.return(new))})};"
      result <- either fail pure (probeAllocation source "Rec.run(machine)(\"entry\")(0)")
      length (fst result) `shouldBe` 2
      length (snd result) `shouldBe` 8
    it "executes a duplicate alpha-equivalent association only once before and after reconstruction" $ do
      let source = "f={?x=>new;?y=>new};"
      reconstructed <- case Probe.probe "duplicate-allocation-source" source "f" of
        Probe.Success [Probe.Reusable expression] -> pure expression
        other -> fail ("expected a reusable allocation-bearing relation: " ++ show other)
      mapM_ (\program -> mapM_ (\query -> do
        let result = probeAllocation program query
        fmap (length . fst) result `shouldBe` Right 1
        fmap (length . snd) result `shouldBe` Right 9) ["f(0)", "(...f)(0)"])
        [source, "f=" ++ reconstructed ++ ";"]
      fmap (length . fst) (probeAllocation source "...f") `shouldBe` Right 1
    it "preserves duplicate-rule allocation counts with a shared logical capture" $ do
      let source = "c=free;f={?x=>(c,new);?y=>(c,new)};"
      reconstructed <- case Probe.probeSnapshot "duplicate-capture-source" source "f" of
        Probe.Success [Probe.Reusable expression] -> pure expression
        Probe.Constrained [Probe.Reusable expression] -> pure expression
        other -> fail ("expected reusable shared captures: " ++ show other)
      mapM_ (\program -> do
        let result = probeAllocation program "f(0)"
        fmap (length . fst) result `shouldBe` Right 1
        fmap (length . snd) result `shouldBe` Right 9)
        [source, "f=" ++ reconstructed ++ ";"]
    it "does not merge rules capturing independent logical variables" $ do
      let source = "c=free;d=free;f={?x=>(c,new);?y=>(d,new)};"
      reconstructed <- case Probe.probeSnapshot "independent-capture-source" source "f" of
        Probe.Success [Probe.Reusable expression] -> pure expression
        Probe.Constrained [Probe.Reusable expression] -> pure expression
        other -> fail ("expected reusable independent captures: " ++ show other)
      mapM_ (\program -> do
        let result = probeAllocation program "f(0)"
        -- A constrained joint solution space occupies one protocol packet;
        -- two consumed identities prove both distinct callable alternatives ran.
        fmap (not . null . fst) result `shouldBe` Right True
        fmap (length . snd) result `shouldBe` Right 8)
        [source, "f=" ++ reconstructed ++ ";"]
    it "ignores unrelated refinement records when deduplicating callable alternatives" $ do
      let source = "aux=free;first=?x=>new;required=({3=>{}})(aux);second=?y=>new;f={first;second};"
      reconstructed <- case Probe.probe "irrelevant-context-source" source "f" of
        Probe.Success [Probe.Reusable expression] -> pure expression
        Probe.Constrained [Probe.Reusable expression] -> pure expression
        other -> fail ("expected reusable callable alternatives: " ++ show other)
      mapM_ (\program -> do
        let result = probeAllocation program "f(0)"
        fmap (length . fst) result `shouldBe` Right 1
        fmap (length . snd) result `shouldBe` Right 9)
        [source, "f=" ++ reconstructed ++ ";"]
    it "deduplicates known callable members before demanding a pending cloud" $ do
      let identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "pending-duplicate-source"
              "pending=free;f={?x=>new;?y=>new;pending(0)};" "f(0)") identifiers
      case result of
        Probe.Partial values _ _ -> length values `shouldBe` 1
        other -> fail ("expected known results and retained stopped work: " ++ show other)
      length remaining `shouldBe` 9
    it "preserves duplicate module-producing rule allocation counts across reconstruction" $ do
      let source = "f={?x=>module M{tag=new;};?y=>module M{tag=new;}};"
      reconstructed <- case Probe.probe "duplicate-module-source" source "f" of
        Probe.Success [Probe.Reusable expression] -> pure expression
        other -> fail ("expected reusable module-producing rules: " ++ show other)
      mapM_ (\program -> do
        let result = probeAllocation program "f(0)"
        fmap (length . fst) result `shouldBe` Right 1
        fmap (length . snd) result `shouldBe` Right 9)
        [source, "f=" ++ reconstructed ++ ";"]
    it "preserves independent applicability contexts even when captured values coincide" $ do
      let source = "c=free;d=free;left=({3=>{}})(c);right=({3=>{}})(d);f={?x=>(c,new);?y=>(d,new)};"
      reconstructed <- case Probe.probeSnapshot "resolved-capture-source" source "f" of
        Probe.Success [Probe.Reusable expression] -> pure expression
        Probe.Constrained [Probe.Reusable expression] -> pure expression
        other -> fail ("expected reusable resolved captures: " ++ show other)
      let original = probeAllocation source "f(0)"
          restored = probeAllocation ("f=" ++ reconstructed ++ ";") "f(0)"
      fmap (not . null . fst) original `shouldBe` Right True
      fmap (length . snd) restored `shouldBe` fmap (length . snd) original
    it "preserves applicability nested inside captured tuple values" $ do
      let source = "c=free;d=free;left=({3=>{}})(c);right=({3=>{}})(d);boxedC=(c,);boxedD=(d,);f={?x=>(boxedC,new);?y=>(boxedD,new)};"
      reconstructed <- case Probe.probeSnapshot "nested-capture-source" source "f" of
        Probe.Success [Probe.Reusable expression] -> pure expression
        Probe.Constrained [Probe.Reusable expression] -> pure expression
        other -> fail ("expected reusable nested captures: " ++ show other)
      let original = probeAllocation source "f(0)"
          restored = probeAllocation ("f=" ++ reconstructed ++ ";") "f(0)"
      fmap (not . null . fst) original `shouldBe` Right True
      fmap (length . snd) restored `shouldBe` fmap (length . snd) original
    it "preserves nominal identity through differently named captures" $ do
      let result = probeAllocation "tag=new;alias=tag;f=?x=>tag;g=?y=>alias;" "({f=>7})(g)"
      fmap fst result `shouldBe` Right [Probe.Reusable "7"]
      fmap (length . snd) result `shouldBe` Right 9
    it "distinguishes independently allocated captured tags" $ do
      let result = probeAllocation "a=new;b=new;f=?x=>a;g=?y=>b;" "({f=>7})(g)"
      fmap fst result `shouldBe` Right []
      fmap (length . snd) result `shouldBe` Right 8
  describe "stopped complement allocation support" $ do
    it "does not replay an evaluated callable body that returns no outputs" $ do
      let identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result,remaining) = State.runState
            (Probe.probeWith Fresh.fromList "empty-body-complement" ""
              "not ((?ignored=>(let{tag=new;}in ...{})) 0)") identifiers
      result `shouldBe` Probe.Success [Probe.Reusable "{}"]
      remaining `shouldBe` drop 1 identifiers
    it "resumes a conditional complement without replaying its evaluated callable body" $ do
      let source = "gate=free;eq=?v=>v=>{};"
          query = "not ((?ignored=>(let{tag=new;}in (7:gate))) 0)"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (original,remaining) = State.runState
            (Probe.probeWith Fresh.fromList "conditional-body-complement" source query) identifiers
      remaining `shouldBe` drop 1 identifiers
      rendered <- case original of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable conditional complement; got " ++ show other)
      let saved = source ++ "saved=" ++ rendered ++ ";first=eq gate 3;second=eq gate 5;"
          (resumed,after) = State.runState
            (Probe.probeWith Fresh.fromList "conditional-body-resumed" saved "saved") remaining
      resumed `shouldBe` Probe.Success [Probe.Reusable "{}"]
      after `shouldBe` remaining
    it "does not replay a resolved allocation from its discarded argument" $ do
      let source = "x=free;g=free;eq=?v=>v=>{};"
          query = "not ((?ignored=>g 0) (let{tag=new;}in x))"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (original,remaining) = State.runState
            (Probe.probeWith Fresh.fromList "complement-allocation" source query) identifiers
      remaining `shouldBe` drop 1 identifiers
      rendered <- case original of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable stopped complement; got " ++ show other)
      let saved = source ++ "saved=" ++ rendered ++ ";"
          observe suffix = State.runState
            (Probe.probeWith Fresh.fromList "complement-allocation-resume" (saved ++ suffix) "saved") remaining
          (again,after) = observe ""
      after `shouldBe` remaining
      again `shouldBe` original
      mapM_ (\suffix -> observe suffix `shouldBe` (Probe.NoOutputs,remaining))
        ["a=eq x 3;b=eq x 5;", "selected=eq g (0=>7);"]
  describe "finite materialization preserves unresolved allocations" $ do
    it "allocates a positively guarded target once across condition alternatives" $ do
      let source = "eq=?v=>v=>{};x=free;y=free;tag=new:...{eq x 3;eq y 4};"
          allocated = probeAllocation source "tag"
      -- Scoped availability can occupy several packets for the same symbol.
      -- Count consumed identities, not reconstructed guard alternatives.
      fmap (length . snd) allocated `shouldBe` Right 9
      fmap (not . null . fst) allocated `shouldBe` Right True
      mapM_ (\guard -> fmap (not . null . fst)
        (probeAllocation source ("tag" ++ guard)) `shouldBe` Right True)
        [":eq x 3", ":eq y 4"]
      fmap fst (probeAllocation source ("tag" ++ ":eq x 5:eq y 6")) `shouldBe` Right []
    it "allocates a whole-rule guarded output once across condition alternatives" $ do
      let source = "eq=?v=>v=>{};x=free;y=free;g=(?ignored=>new):...{eq x 3;eq y 4};"
          allocated = probeAllocation source "g 0"
      -- Scoped availability can occupy several packets for the same symbol.
      -- Count consumed identities, not reconstructed guard alternatives.
      fmap (length . snd) allocated `shouldBe` Right 9
      fmap (not . null . fst) allocated `shouldBe` Right True
      mapM_ (\guard -> fmap (not . null . fst)
        (probeAllocation source ("(g 0)" ++ guard)) `shouldBe` Right True)
        [":eq x 3", ":eq y 4"]
      fmap fst (probeAllocation source ("(g 0)" ++ ":eq x 5:eq y 6")) `shouldBe` Right []
    it "does not allocate a whole-rule output before its parameter is supplied" $
      noSpeculativeAllocation "eq=?v=>v=>{};g=(?n=>new):eq n 3;" "g"
    it "does not execute a finite rule's new while constructing or inspecting it" $
      noSpeculativeAllocation
        "domain = {1=>{}}; f = ?x => (new : domain(x));" "f"
    it "does not execute an allocator reached through a qualified captured name" $
      noSpeculativeAllocation
        "namespace Factory { emit = ?ignored => new; } domain = {1=>{}}; f = ?x => (Factory.emit(x) : domain(x));" "f"
    it "does not allocate while discovering the range of an inverse input pattern" $
      noSpeculativeAllocation
        "domain = {1=>{}}; f = ?x => (new : domain(x)); inverse = f(?x) => x;" "inverse"
    it "does not allocate while finding a composition preimage" $ do
      library <- readFile "library/next/relations.exfol"
      noSpeculativeAllocation
        (library ++ "Case=module C{P=import Standard.Prelude; f=?x=>new; subject=P.then(f,{3=>9});};") "Case.subject"
    it "does not invoke a captured allocator while finding a composition preimage" $ do
      library <- readFile "library/next/relations.exfol"
      noSpeculativeAllocation
        (library ++ "namespace Factory{emit=?x=>new;} Case=module C{P=import Standard.Prelude; f=?x=>Factory.emit(x); subject=P.then(f,{3=>9});};") "Case.subject"
    it "still allocates once when the finite rule is actually called" $ do
      let allocated = probeAllocation
            "domain = {1=>{}}; f = ?x => (new : domain(x));" "f(1)"
      fmap (length . snd) allocated `shouldBe` Right 9
    it "shares one resolved declaration allocation across required logical alternatives" $ do
      let source = "x = free; finite = {1=>{};2=>{}}; required = finite(x); tag = new;"
          inspect query = State.runState
            (Probe.probeWith Fresh.fromList "branch-allocation" source query)
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = inspect "tag"
      result `shouldBe` Probe.Success [Probe.Reusable "tag"]
      remaining `shouldBe` [UUID.fromWords 0 0 0 identifier | identifier <- [2..10]]
      -- Reusing the source reference must not re-run its resolved new. A new
      -- probe prepares the source once, then inspects that same named identity.
      inspect "({tag => tag})(tag)" `shouldBe` (result, remaining)
    it "does not allocate a normalized parameterized rule output during construction" $ do
      let allocated = probeAllocation "make=(?ignored,((?x=>x)5))=>new;" "make"
      fmap (length . snd) allocated `shouldBe` Right 10
    it "keeps normalized parameterized rule outputs fresh per actual call" $ do
      let allocated = probeAllocation "make=(?ignored,((?x=>x)5))=>new;" "(make(1,5),make(2,5))"
      fmap (length . snd) allocated `shouldBe` Right 8
    it "does not turn a parameterless rule into an eagerly allocated row" $ do
      let source = "make=((?x=>x)5)=>new;"
      fmap (length . snd) (probeAllocation source "make") `shouldBe` Right 10
      fmap (length . snd) (probeAllocation source "(make(5),make(5))") `shouldBe` Right 8
    it "keeps allocations in separate actual calls independent" $ do
      let allocated = probeAllocation "make = ?ignored => new;" "(make(1), make(2))"
      fmap (length . snd) allocated `shouldBe` Right 8
    it "allocates an independent nominal binding once after another component becomes inconsistent" $ do
      let source = "x=free; same=(?a,a)=>a; first=same((x,3)); second=same((x,5)); tag=new;"
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "independent-allocation" source "tag")
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
      result `shouldBe` Probe.Success [Probe.Reusable "tag"]
      remaining `shouldBe` [UUID.fromWords 0 0 0 identifier | identifier <- [2..10]]
    it "distinguishes source allocations reached in different logical alternatives" $ do
      let source = "x=free; finite={1=>{};2=>{}}; required=finite(x); first={1=>{}}; second={2=>{}}; tags={(1=>(new:first(x)));(2=>(new:second(x)))};"
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "positional-allocation" source "tags")
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
      case result of
        Probe.Success _ -> pure ()
        Probe.Constrained _ -> pure ()
        other -> fail ("expected successful symbolic tags; got " ++ show other)
      -- Each guarded source occurrence runs in one world. Counting dynamic
      -- allocator calls alone would alias the two distinct source positions.
      remaining `shouldBe` [UUID.fromWords 0 0 0 identifier | identifier <- [3..10]]
    it "reconstructs nominal references and logical variables in one joint source" $ do
      let source = "x=free; tag=new;"
          inspect query = State.evalState
            (Probe.probeWith Fresh.fromList "nominal-logical-source" source query)
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
      representation <- case inspect "(x,tag)" of
        Probe.Constrained [Probe.Reusable expression] -> pure expression
        other -> fail ("expected joint reusable nominal/logical source; got " ++ show other)
      representation `shouldSatisfy` List.isInfixOf "tag"
      inspect representation `shouldBe` Probe.Constrained [Probe.Reusable representation]
    it "retains an allocated nominal argument when lookup stops" $ do
      let source = "target=free; tag=new;"
          inspect query = State.runState
            (Probe.probeWith Fresh.fromList "stopped-nominal-source" source query)
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = inspect "target(tag)"
      representation <- case result of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable stopped nominal lookup; got " ++ show other)
      remaining `shouldBe` [UUID.fromWords 0 0 0 identifier | identifier <- [2..10]]
      representation `shouldSatisfy` List.isInfixOf "tag"
      representation `shouldSatisfy` (not . List.isInfixOf "new")
      case inspect representation of
        (Probe.Stopped (Probe.Reusable again) _, after) -> do
          again `shouldBe` representation
          after `shouldBe` remaining
        other -> fail ("expected same stopped lookup after reconstruction; got " ++ show other)
    it "retains a resolved nominal field around stopped structural work" $ do
      let source = "f=free; tag=new;"
          inspect query = State.runState
            (Probe.probeWith Fresh.fromList "structural-nominal" source query)
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = inspect "[tag,f(1)]"
      representation <- case result of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable structural nominal stop; got " ++ show other)
      representation `shouldSatisfy` List.isInfixOf "tag"
      representation `shouldSatisfy` (not . List.isInfixOf "new")
      remaining `shouldBe` [UUID.fromWords 0 0 0 identifier | identifier <- [2..10]]
      case inspect representation of
        (Probe.Stopped (Probe.Reusable again) _, after) -> do
          again `shouldBe` representation
          after `shouldBe` remaining
        other -> fail ("expected stable structural nominal stop; got " ++ show other)
    it "does not allocate a deferred guarded new while stopping or reconstructing" $ do
      let source = "f=free;"
          inspect query = State.runState
            (Probe.probeWith Fresh.fromList "future-nominal" source query)
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = inspect "new:f(1)"
      representation <- case result of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable deferred allocation; got " ++ show other)
      representation `shouldSatisfy` List.isInfixOf "new"
      remaining `shouldBe` [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
      case inspect representation of
        (Probe.Stopped (Probe.Reusable again) _, after) -> do
          again `shouldBe` representation
          after `shouldBe` remaining
        other -> fail ("expected stable deferred allocation; got " ++ show other)
    it "does not allocate inside a deferred module while reconstructing" $ do
      let source = "f=free;"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          inspect query = State.runState
            (Probe.probeWith Fresh.fromList "future-module-nominal" source query) identifiers
          (result, remaining) = inspect "(module M{tag=new;}):f(1)"
      representation <- case result of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable deferred module; got " ++ show other)
      remaining `shouldBe` identifiers
      case inspect representation of
        (Probe.Stopped (Probe.Reusable again) _, after) -> do
          again `shouldBe` representation
          after `shouldBe` identifiers
        other -> fail ("expected stable deferred module; got " ++ show other)
    it "retains ordinary-import nominal identity while resuming pending exports" $ do
      let source = "Template=module Pending{tag=new;target=free;result=target(1);};" ++
            "App=module Application{A=import Template;B=import Template;required=({{1=>9}=>{}})(A.target);same={A.tag=>7}(B.tag);result=[same,A.result];};"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "pending-module-nominal" source "App.result") identifiers
      result `shouldBe` Probe.Success [Probe.Reusable "{(0 => 7); (1 => 9)}"]
      remaining `shouldBe` drop 1 identifiers
    it "uses qualified nominal references from an unfinished module" $ do
      let source = "Template=module Pending{tag=new;target=free;result=target(1);};"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "pending-module-nominal-reference" source "Template.tag") identifiers
      result `shouldBe` Probe.Success [Probe.Reusable "Template.tag"]
      remaining `shouldBe` drop 1 identifiers
    it "shares a resumed allocating binding with closures capturing that binding" $ do
      let source = "Template=module Pending{target=free;result=new:target(1);read=?ignored=>result;};" ++
            "App=module Application{A=import Template;required=({{1=>{}}=>{}})(A.target);same={A.result=>7}(A.read(0));};"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "pending-allocation-capture" source "App.same") identifiers
      result `shouldBe` Probe.Success [Probe.Reusable "7"]
      remaining `shouldBe` drop 1 identifiers
    it "preserves pending allocation sharing through whole-module reconstruction" $ do
      let template = "Template=module Pending{target=free;result=new:target(1);read=?ignored=>result;};"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          inspect source query = State.runState
            (Probe.probeWith Fresh.fromList "pending-allocation-round-trip" source query) identifiers
          (saved, before) = inspect template "Template"
      representation <- case saved of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable pending module; got " ++ show other)
      before `shouldBe` identifiers
      let source = "Restored=" ++ representation ++ ";" ++
            "App=module Application{A=import Restored;required=({{1=>{}}=>{}})(A.target);same={A.result=>7}(A.read(0));};"
          (result, remaining) = inspect source "App.same"
      result `shouldBe` Probe.Success [Probe.Reusable "7"]
      remaining `shouldBe` drop 1 identifiers
    it "shares an allocating export with a saved dependent alias regardless of lookup order" $ do
      let source = "Template=module Pending{target=free;result=new:target(1);read=?ignored=>result;alias=read(0);};" ++
            "App=module Application{A=import Template;required=({{1=>{}}=>{}})(A.target);same={A.result=>7}(A.alias);};"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "pending-allocation-alias" source "App.same") identifiers
      result `shouldBe` Probe.Success [Probe.Reusable "7"]
      remaining `shouldBe` drop 1 identifiers
    it "shares resumed allocation under query-local refinement without modifying source bindings" $ do
      let source = "Template=module Pending{target=free;result=new:target(1);read=?ignored=>result;};"
          query = "({Template.result=>7})(Template.read(0)):({{1=>9}=>{}})(Template.target)"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "query-pending-allocation" source query) identifiers
      (result, remaining) `shouldBe` (Probe.Success [Probe.Reusable "7"], drop 1 identifiers)
    it "keeps resumed allocation completion local to each probe" $ do
      let source = "Template=module Pending{target=free;result=new:target(1);read=?ignored=>result;};"
          query = "({Template.result=>7})(Template.read(0)):({{1=>9}=>{}})(Template.target)"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          inspect = Probe.probeWith Fresh.fromList "query-allocation-isolation" source query
          (results, remaining) = State.runState ((,) <$> inspect <*> inspect) identifiers
      (results, remaining) `shouldBe`
        ((Probe.Success [Probe.Reusable "7"], Probe.Success [Probe.Reusable "7"]), drop 2 identifiers)
    it "does not identify separate pending allocations by their identical expressions" $ do
      let source = "A=module Pending{target=free;result=new:target(1);read=?ignored=>result;};" ++
            "B=module Pending{target=free;result=new:target(1);read=?ignored=>result;};"
          query = "({A.result=>7})(B.read(0)):[({{1=>9}=>{}})(A.target),({{1=>9}=>{}})(B.target)]"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "query-allocation-occurrences" source query) identifiers
      (result, remaining) `shouldBe` (Probe.NoOutputs, drop 2 identifiers)
    it "does not expose later repeated-key contributions through an earlier capture" $ do
      let source = "Template=module Pending{target=free;result=new:target(1);read=?ignored=>result;result=7;};" ++
            "App=module Application{A=import Template;required=({{1=>9}=>{}})(A.target);output=({7=>0})(A.read(0));};"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "captured-allocation-occurrence" source "App.output") identifiers
      (result, remaining) `shouldBe` (Probe.NoOutputs, drop 1 identifiers)
    it "shares resumed allocation across tuple fields" $ do
      let source = "Template=module Pending{target=free;result=new:target(1);read=?ignored=>result;};same=(?a,a)=>7;"
          query = "same((Template.result,Template.read(0))):({{1=>9}=>{}})(Template.target)"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "tuple-allocation-sharing" source query) identifiers
      (result, remaining) `shouldBe` (Probe.Success [Probe.Reusable "7"], drop 1 identifiers)
    it "preserves earlier repeated-key captures when reconstructing a pending module" $ do
      let template = "Template=module Pending{target=free;result=new:target(1);read=?ignored=>result;result=7;read2=read;};"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          inspect source query = State.runState
            (Probe.probeWith Fresh.fromList "reconstructed-capture-occurrence" source query) identifiers
          (saved, before) = inspect template "Template"
      representation <- case saved of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable pending module; got " ++ show other)
      before `shouldBe` identifiers
      let restored = "Restored=" ++ representation ++ ";"
          application = "App=module Application{A=import Restored;required=({{1=>9}=>{}})(A.target);output=({7=>0})(A.read2(0));};"
      inspect (restored ++ application) "App.output" `shouldBe` (Probe.NoOutputs, drop 1 identifiers)
      case inspect restored "Restored" of
        (Probe.Stopped (Probe.Reusable again) _, remaining) -> do
          again `shouldBe` representation
          remaining `shouldBe` identifiers
        other -> fail ("expected canonical pending module; got " ++ show other)
    it "shares resumed allocation through precipitation and cloud construction" $ do
      let source = "Template=module Pending{target=free;result=new:target(1);read=?ignored=>result;};"
          query = "({Template.result=>7})(...{Template.result;Template.read(0)}):({{1=>9}=>{}})(Template.target)"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "cloud-allocation-sharing" source query) identifiers
      (result, remaining) `shouldBe` (Probe.Success [Probe.Reusable "7"], drop 1 identifiers)
    it "shares resumed allocation across association keys and outputs" $ do
      let source = "Template=module Pending{target=free;result=new:target(1);read=?ignored=>result;};"
          query = "({Template.result=>7})((Template.result=>Template.read(0))(Template.result)):({{1=>9}=>{}})(Template.target)"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "row-allocation-sharing" source query) identifiers
      (result, remaining) `shouldBe` (Probe.Success [Probe.Reusable "7"], drop 1 identifiers)
    it "shares a resumed allocating call whose unrestricted argument is ignored" $ do
      let source = "same=(?a,a)=>a;Template=module Pending{f=free;x=free;result=f(x);read=?ignored=>result;};"
          query = "({Template.result=>7})(Template.read(0)):same((Template.f,(?ignored=>new)))"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "ignored-symbolic-allocation" source query) identifiers
      (result, remaining) `shouldBe` (Probe.Success [Probe.Reusable "7"], drop 1 identifiers)
    it "shares newly completed allocation leaves while another result remains pending" $ do
      let source = "T=module Pending{a=free;b=free;result=...{new:a(1);b(1)};read=?ignored=>result;};"
          query = "...{7;({T.result=>9})(T.read(0))}:({{1=>9}=>{}})(T.a)"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "mixed-allocation-sharing" source query) identifiers
      case result of
        Probe.Partial outputs _ _ -> outputs `shouldSatisfy` elem (Probe.Reusable "7")
        other -> fail ("expected known output and unfinished work; got " ++ show other)
      remaining `shouldBe` drop 1 identifiers
    it "keeps suspended allocations distinct from generated complete-product references" $ do
      let source = "T=module Pending{a=free;result=[new,7,8,9,10]:a(1);read=?ignored=>result;};"
          query = "({T.result=>9})(T.read(0)):({{1=>9}=>{}})(T.a)"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "suspended-generated-hygiene" source query) identifiers
      (result, remaining) `shouldBe` (Probe.Success [Probe.Reusable "9"], drop 1 identifiers)
    it "freshens suspended allocation occurrences independently in ordinary imports" $ do
      let source = "Template=module Pending{target=free;result=new:target(1);};" ++
            "App=module Application{A=import Template;B=import Template;" ++
            "first=({{1=>9}=>{}})(A.target);second=({{1=>9}=>{}})(B.target);" ++
            "output=not({A.result=>{}}(B.result));};"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "imported-suspended-allocation" source "App.output") identifiers
      (result, remaining) `shouldBe` (Probe.Success [Probe.Reusable "{}"], drop 2 identifiers)
    it "keeps separate calls fresh when their allocating bodies initially stop" $ do
      let source = "make=?f=>(new:f(1));T=module Pending{target=free;first=make(target);second=make(target);};"
          query = "not({T.first=>{}}(T.second)):({{1=>9}=>{}})(T.target)"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "separate-stopped-calls" source query) identifiers
      (result, remaining) `shouldBe` (Probe.Success [Probe.Reusable "{}"], drop 2 identifiers)
    it "does not allocate when a resumed guard is proved absent" $ do
      let source = "Template=module Pending{target=free;result=new:target(1);};" ++
            "App=module Application{A=import Template;required=({{}=>{}})(A.target);};"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "absent-suspended-allocation" source "App.A.result") identifiers
      (result, remaining) `shouldBe` (Probe.NoOutputs, identifiers)
    it "allocates a guarded target once when a known witness covers the pending condition" $ do
      let source = "T=module Witness{f=free;tag=new:...{9;f(1)};read=?ignored=>tag;};"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "known-guard-allocation" source
              "({T.tag=>7})(T.read(0))") identifiers
      (result, remaining) `shouldBe` (Probe.Success [Probe.Reusable "7"], drop 1 identifiers)
    it "reuses a conditional guard preview allocation when another world later succeeds" $ do
      let source = "T=module Witness{x=free;f=free;" ++
            "tag=new:...{({3=>9})(x);f(1)};read=?ignored=>tag;};"
          query = "({T.tag=>7})(T.read(0)):[({4=>{}})(T.x),({{1=>9}=>{}})(T.f)]"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "conditional-guard-allocation" source query) identifiers
      (result, remaining) `shouldBe` (Probe.Success [Probe.Reusable "7"], drop 1 identifiers)
    it "reconstructs qualified pending captures without replaying their shared allocation" $ do
      let source = "Template=module Pending{target=free;result=new:target(1);};" ++
            "M=module Captured{target=Template.target;result=Template.result;read=?ignored=>Template.result;};"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          inspect definitions query = State.runState
            (Probe.probeWith Fresh.fromList "qualified-pending-allocation" definitions query) identifiers
      representation <- case inspect source "M" of
        (Probe.Stopped (Probe.Reusable expression) _, remaining) -> do
          remaining `shouldBe` identifiers
          pure expression
        other -> fail ("expected reusable unallocated qualified captures; got " ++ show other)
      let restored = source ++ "Restored=" ++ representation ++ ";"
      case inspect restored "Restored" of
        (Probe.Stopped (Probe.Reusable again) _, remaining) -> do
          again `shouldBe` representation
          remaining `shouldBe` identifiers
        other -> fail ("expected canonical unallocated qualified captures; got " ++ show other)
      inspect restored "({Restored.result=>9})(Restored.read(0)):({{1=>9}=>{}})(Restored.target)"
        `shouldBe` (Probe.Success [Probe.Reusable "9"], drop 1 identifiers)
    it "keeps complete-product binders clear of qualified capture helpers" $ do
      let source = "Template=module Pending{target=free;result=new:target(1);};" ++
            "M=module Captured{target=Template.target;result=Template.result;read=?ignored=>[7,Template.result];};"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          inspect definitions query = State.runState
            (Probe.probeWith Fresh.fromList "qualified-product-hygiene" definitions query) identifiers
      representation <- case inspect source "M" of
        (Probe.Stopped (Probe.Reusable expression) _, remaining) -> do
          remaining `shouldBe` identifiers
          pure expression
        other -> fail ("expected reusable product closure; got " ++ show other)
      let restored = source ++ "Restored=" ++ representation ++ ";"
      case inspect restored "Restored" of
        (Probe.Stopped (Probe.Reusable again) _, remaining) -> do
          again `shouldBe` representation
          remaining `shouldBe` identifiers
        other -> fail ("expected canonical product closure; got " ++ show other)
      inspect restored "({(7,Restored.result)=>9})(Restored.read(0)):({{1=>9}=>{}})(Restored.target)"
        `shouldBe` (Probe.Success [Probe.Reusable "9"], drop 1 identifiers)
    it "shares a pending binding through an ordinary module reader closure" $ do
      let source = "Restored=(?qTarget=>(?qThunk=>module Pending{" ++
            "target=qTarget;result=...{qThunk(0);7};read=?ignored=>qThunk(0);})" ++
            "((module Saved{value=new:qTarget(1);reader=?ignored=>value;})(\"reader\")))(free);" ++
            "App=module Application{A=import Restored;required=({{1=>9}=>{}})(A.target);output=({7=>0})(A.read(0));};"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "pending-reader-sharing" source "App.output") identifiers
      (result, remaining) `shouldBe` (Probe.NoOutputs, drop 1 identifiers)
    it "does not replay one allocating call across required logical worlds" $ do
      let source = "x=free; finite={1=>{};2=>{}}; required=finite(x); make=?ignored=>new;"
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "tail-call-allocation" source "make(x)")
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
      -- This boundary does not require completing the ambiguous allocating
      -- call. It requires inspection to preserve the ordinary evaluator's
      -- no-replay guarantee even when tail inspection gains more capabilities.
      case result of
        Probe.Refused _ -> length remaining `shouldBe` 10
        Probe.Success _ -> length remaining `shouldBe` 9
        Probe.Constrained _ -> length remaining `shouldBe` 9
        other -> fail ("expected a preserved allocation boundary; got " ++ show other)
    it "does not replay an allocating input guard across required logical worlds" $ do
      let source = "x=free;finite={1=>{};2=>{}};required=finite(x);identity=?v=>v;"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "input-match-allocation" source
              "(identity ((?a : new)=>0))(x)") identifiers
      case result of
        Probe.Refused _ -> length remaining `shouldBe` 10
        Probe.Success _ -> length remaining `shouldBe` 9
        Probe.Constrained _ -> length remaining `shouldBe` 9
        other -> fail ("expected structurally shared input allocation or safe refusal; got " ++ show other)
    it "does not replay a resumed allocating callee across required logical worlds" $ do
      let source = "eq=?v=>v=>v;x=free;finite={1=>{};2=>{}};required=finite(x);" ++
            "f=free;callable=f(0);selected=eq f (0=>(?ignored=>new));"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "resumed-call-allocation" source "callable(x)") identifiers
      case result of
        Probe.Refused _ -> length remaining `shouldBe` 10
        Probe.Success _ -> length remaining `shouldBe` 9
        Probe.Constrained _ -> length remaining `shouldBe` 9
        other -> fail ("expected preserved resumed allocation boundary; got " ++ show other)
    it "does not replay an allocating call over mixed known and stopped arguments" $ do
      let source = "x=free;finite={1=>{};2=>{}};required=finite x;g=free;pending=g 0;make=?ignored=>new;"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "mixed-argument-allocation" source
              "make (...{x;pending})") identifiers
      case result of
        Probe.Refused _ -> length remaining `shouldBe` 10
        Probe.Success _ -> length remaining `shouldBe` 9
        Probe.Constrained _ -> length remaining `shouldBe` 9
        Probe.Partial _ _ _ -> length remaining `shouldBe` 9
        Probe.Stopped _ _ -> length remaining `shouldSatisfy` (>= 9)
        other -> fail ("expected preserved mixed allocation boundary; got " ++ show other)
    it "retains a pending function call as one allocation occurrence after refinement" $ do
      let source = "eq=?v=>v=>v;x=free;finite={1=>{};2=>{}};required=finite x;" ++
            "f=free;answer=f(x);selected=eq f (?ignored=>new);"
          identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          (result, remaining) = State.runState
            (Probe.probeWith Fresh.fromList "pending-function-allocation" source "answer") identifiers
      case result of
        Probe.Refused _ -> length remaining `shouldBe` 10
        Probe.Success _ -> length remaining `shouldBe` 9
        Probe.Constrained _ -> length remaining `shouldBe` 9
        Probe.Partial _ _ _ -> length remaining `shouldBe` 9
        Probe.Stopped _ _ -> length remaining `shouldSatisfy` (>= 9)
        other -> fail ("expected retained pending call or structurally shared allocation; got " ++ show other)
    it "keeps generated residual binders distinct from nominal extraction names" $ do
      let source = "free0=new; target=free;"
          inspect query = State.evalState
            (Probe.probeWith Fresh.fromList "residual-name-hygiene" source query)
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
      representation <- case inspect "target(free0)" of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected stopped nominal lookup; got " ++ show other)
      case inspect representation of
        Probe.Stopped (Probe.Reusable again) _ -> again `shouldBe` representation
        other -> fail ("expected hygienic residual source; got " ++ show other)
    it "keeps reconstructed local rule binders distinct from nominal capture names" $ do
      let source = "q0=new; f=?ignored=>q0;"
          inspect query = State.evalState
            (Probe.probeWith Fresh.fromList "closure-name-hygiene" source query)
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
      representation <- case inspect "f" of
        Probe.Success [Probe.Reusable expression] -> pure expression
        other -> fail ("expected nominal closure source; got " ++ show other)
      inspect ("(" ++ representation ++ ")(5)") `shouldBe` Probe.Success [Probe.Reusable "q0"]
    it "retains nominal operands around pending application continuations" $ do
      let source = "target=free; tag=new;"
          inspect query = State.runState
            (Probe.probeWith Fresh.fromList "pending-nominal-continuation" source query)
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
          check query = do
            representation <- case inspect query of
              (Probe.Stopped (Probe.Reusable expression) _, remaining) -> do
                remaining `shouldBe` [UUID.fromWords 0 0 0 identifier | identifier <- [2..10]]
                pure expression
              other -> fail ("expected pending nominal continuation for " ++ query ++ "; got " ++ show other)
            representation `shouldSatisfy` List.isInfixOf "tag"
            case inspect representation of
              (Probe.Stopped (Probe.Reusable again) _, remaining) -> do
                again `shouldBe` representation
                remaining `shouldBe` [UUID.fromWords 0 0 0 identifier | identifier <- [2..10]]
              other -> fail ("expected retained pending continuation; got " ++ show other)
      check "(target(1))(tag)"
      check "(?ignored=>tag)(target(1))"
  describe "allocation inside symbolic construction" $ do
    it "evaluates one guarded allocation once across successful contexts" $ do
      let allocated = probeAllocation "x=free; finite={1=>{};2=>{}};" "new : finite(x)"
      fmap (length . snd) allocated `shouldBe` Right 9
    it "shares one indexed output allocation across required contexts" $ do
      let allocated = probeAllocation "x=free; finite={1=>{};2=>{}}; required=finite(x);" "{x=>new}"
      fmap (length . snd) allocated `shouldBe` Right 9
    it "keeps two distinct guarded allocation occurrences separate" $ do
      let allocated = probeAllocation "x=free; finite={1=>{};2=>{}};" "{(new : finite(x)); (new : finite(x))}"
      fmap (length . snd) allocated `shouldBe` Right 8
  describe "runtime registration checks symbol identity" $ do
    it "does not dispatch a string that happens to spell an operation name" $ do
      plan <- prepared "main = (\"write\", \"bad\", Standard.IO.done);"
      Effects.simulate Effects.emptyWorld plan `shouldSatisfy` isLeft
    it "does not dispatch an unregistered fresh tag" $ do
      plan <- prepared "App = module Application { tag = new; main = (tag, \"bad\", Standard.IO.done); }; main = App.main;"
      Effects.simulate Effects.emptyWorld plan `shouldSatisfy` isLeft
    it "rejects registering the same tag for two handlers" $ do
      program <- linked "main = Standard.IO.done;"
      let registry = [(["Standard","IO","writeTag"], "write"), (["Standard","IO","writeTag"], "writeError")]
      fmap (const ()) (prepareWith registry program) `shouldSatisfy` isLeft
    it "rejects a ground value as a registration key" $ do
      program <- linked "bad = \"write\"; main = Standard.IO.done;"
      fmap (const ()) (prepareWith [(["bad"], "write")] program) `shouldSatisfy` isLeft

  describe "native registered I/O process boundary" $ do
    it "uses the ordinary imported constructors for pipe input and output" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["run", "--standard-io", "test/next-nominal-io/echo.exfol"] "🌱\npipe text"
      status `shouldBe` Exit.ExitSuccess
      output `shouldBe` "🌱\npipe text"
      errors `shouldBe` ""
    it "writes and reads an actual file through registered request tags" $
      withAbsentPath $ \path -> do
        (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
          ["run", "--standard-io", "test/next-nominal-io/file.exfol"] path
        status `shouldBe` Exit.ExitSuccess
        output `shouldBe` "file text"
        errors `shouldBe` ""
        readFile path >>= (`shouldBe` "file text")

prepared :: String -> IO Effects.Plan
prepared source = do
  program <- linked source
  either fail pure (prepareWith Effects.standardIORegistry program)

prepareWith :: [([String], String)] -> Syntax.Program -> Either String Effects.Plan
prepareWith registry program = State.evalState
  (Effects.prepareRegisteredWith Fresh.fromList registry program)
  [UUID.fromWords 0 0 0 identifier | identifier <- [1..100]]

linked :: String -> IO Syntax.Program
linked source = do
  library <- readFile "library/next/io.exfol"
  either (fail . show) pure (Parser.parseProgram "nominal-io" (library ++ "\n" ++ source))

-- Inject a finite source so inspection cannot hide speculative allocations.
-- These are general relation constructions, independent of the I/O protocol.
probeAllocation :: String -> String -> Either String ([Probe.Output], [UUID.UUID])
probeAllocation source query =
  let identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
      (result, remaining) = State.runState
        (Probe.probeWith Fresh.fromList "allocation-source" source query) identifiers
  in case result of
    Probe.Success values -> Right (values, remaining)
    Probe.Constrained values -> Right (values, remaining)
    Probe.NoOutputs -> Right ([], remaining)
    other -> Left ("allocation probe failed: " ++ show other)

noSpeculativeAllocation :: String -> String -> IO ()
noSpeculativeAllocation source query = do
  result <- either fail pure (probeAllocation source query)
  length (fst result) `shouldBe` 1
  snd result `shouldBe` [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft _ = False

leftContaining :: String -> Either String a -> Bool
leftContaining needle (Left message) = List.isInfixOf needle message
leftContaining _ _ = False

withAbsentPath :: (FilePath -> IO a) -> IO a
withAbsentPath action = do
  temporary <- Directory.getTemporaryDirectory
  Exception.bracket (IO.openTempFile temporary "exfol-nominal-io")
    (\(path, _) -> do exists <- Directory.doesPathExist path; if exists then Directory.removeFile path else pure ())
    (\(path, handle) -> IO.hClose handle >> Directory.removeFile path >> action path)
