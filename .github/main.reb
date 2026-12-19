Rebol [
  purpose: "Specification for the Rebol-GitHub CI workflow"
]

name: "Rebol-GitHub CI"
nest: %Rebol-GitHub.nest
on: [
  push pull_request [branches: [main]]
]
jobs: [
  linux [runs-on: ubuntu-slim]
]
steps: [
  build/plain "GitHub module" %github.reb
  test %unit-tests.r3
  test %ci-setup.r3 env [
    REBOL_SAFE_PASS:         "${{ secrets.REBOL_SAFE_PASS }}"
    REBOL_GITHUB_TEST_TOKEN: "${{ secrets.REBOL_GITHUB_TEST_TOKEN }}"
  ]
  test %ci-test.r3 env [REBOL_SAFE_PASS: "${{ secrets.REBOL_SAFE_PASS }}"]
  upload %github.reb
]