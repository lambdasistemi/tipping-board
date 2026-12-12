import Lake
open Lake DSL

package «tip-board»

@[default_target]
lean_lib TipBoard

@[default_target]
lean_exe «tip-board-driver» where
  root := `TipBoardDriver
