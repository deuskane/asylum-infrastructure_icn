# Mutation testing of the interconnect testbench

The testbench was checked by mutation: a small change of the RTL (a mutant) must make at least one
scenario fail. Each scenario was run alone.

## Table of Contents

1. [Mutants of the interconnect](#mutants-of-the-interconnect)
2. [Mutant of the aborted transfer](#mutant-of-the-aborted-transfer)

## Mutants of the interconnect

31 mutants, all killed:

- arbiter: priority, round-robin pointer, bus release, reset of `busy`, clock enable;
- request gated by the grant, `ready` given to the granted master only;
- address decoders, local address, `re`;
- response merge, responses forced to 0 for the targets not selected;
- default slave;
- `sbi_pipe`: states, registers, enable of each stage.

## Mutant of the aborted transfer

An `sbi_pipe` that gives the response of an aborted transfer to the next one is killed by
`sim_pipe` and `sim_pipeout_abort_next`.
