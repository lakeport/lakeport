import Fixture

unsafe def main : IO Unit := do
  IO.println s!"logical={PrefreezeFixture.logicalSeven}; replacement={PrefreezeFixture.executableNine}"
