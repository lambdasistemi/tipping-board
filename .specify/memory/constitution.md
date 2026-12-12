# Tip board constitution

## Principles

1. **The accepted Lean model governs.** The model under `lean/` is the authority for the behaviour
   and the vocabulary of every layer built after it: the minting policy, a command line, vectors and
   the documentation. Code that contradicts clear Lean is repaired. If the Lean is wrong or
   silent, the change starts in the Lean and the code follows.
2. **Documentation, specifications and acceptance outrank implementation.** Code can be regenerated
   from a good record; the record cannot be regenerated from code. Every change ships its
   documentation in the same diff, acceptance is written in terms a user can see before code is
   written, and cuts land on implementation scope, never on the record.
3. **The simulator follows the model in the same change.** A change to the model updates the
   simulator, its stories and its corpus in the same pull request, and the checks that compare the
   simulator with the model's own output stay green.
4. **A check must be able to fail.** A gate that has not been seen to go red on a fabricated
   violation proves nothing. Every theorem has an executable row, every row is exhibited by a story
   and every guard has a mutant that a theorem kills.
5. **Plain language.** Names say what a thing is. No abbreviation is coined for convenience, and no
   reader-facing page needs a lookup table of labels to be followed.
6. **Every commit is signed.**
7. **Nix owns the toolchain.** The Lean toolchain, Node and the documentation tools come from the
   flake; continuous integration runs the same commands a contributor runs.

## Workflow

- Work on a branch; open a draft pull request at the first coherent candidate.
- A change to `lean/` also updates `simulator/` and `docs/`.
- Releases are automated by release-please from conventional commit messages.

## Governance

An amendment to this constitution is a pull request that states what it changes and why, and it
needs the same checks as any other change.
