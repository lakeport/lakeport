import LakeportCli.Cli

def main (args : List String) : IO UInt32 :=
  LakeportCli.Cli.runCli args
