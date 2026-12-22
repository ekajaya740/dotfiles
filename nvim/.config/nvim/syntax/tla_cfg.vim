" Vim syntax file
" Language:	TLA+ TLC model configuration files
" TLC configs use `\*` line comments and upper-case section keywords.

if exists("b:current_syntax")
  finish
endif

syntax case match

syntax keyword tlaCfgKeyword ALIAS CHECK_DEADLOCK CONSTANT CONSTANTS
      \ CONSTRAINT INIT INVARIANT INVARIANTS NEXT PROPERTIES PROPERTY
      \ SPECIFICATION SYMMETRY VIEW

syntax keyword tlaCfgBoolean TRUE FALSE

syntax match tlaCfgComment '\\\*.*$'
syntax match tlaCfgNumber '\<\d\+\>'
syntax region tlaCfgString start=+"+ end=+"+ oneline
syntax match tlaCfgOperator '=\|<-\|->'

highlight default link tlaCfgKeyword Keyword
highlight default link tlaCfgBoolean Boolean
highlight default link tlaCfgComment Comment
highlight default link tlaCfgNumber Number
highlight default link tlaCfgString String
highlight default link tlaCfgOperator Operator

let b:current_syntax = "tla_cfg"
