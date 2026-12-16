# The checks load as .beam files from build.sh, not through `requires`. build.sh says how to run
# this config.
%{
  configs: [
    %{
      name: "default",
      files: %{
        included: ["apps/*/lib/", "apps/*/test/", "lib/", "test/"],
        excluded: [~r"/_build/", ~r"/deps/"]
      },
      strict: true,
      checks: %{
        enabled: [
          {CodeWriter.Check.AbbreviatedNames, []},
          {CodeWriter.Check.AlphabeticalKeys, []},
          {CodeWriter.Check.AlphabeticalSchemaFields, [files: %{excluded: [~r"/test/"]}]},
          {CodeWriter.Check.AssertCompleteResult, []},
          {CodeWriter.Check.AsyncTestCase, []},
          {CodeWriter.Check.BlankLineAfterDocExample, [files: %{excluded: [~r"/test/"]}]},
          {CodeWriter.Check.CaseErrorPassthrough, []},
          {CodeWriter.Check.CommonLogger, []},
          {CodeWriter.Check.DescribeFunctionArity, []},
          {CodeWriter.Check.DocLineLength, []},
          {CodeWriter.Check.DocModuleName, []},
          {CodeWriter.Check.DocTableAlignment, []},
          {CodeWriter.Check.FactoryTestData, []},
          {CodeWriter.Check.FunctionBodyForm, []},
          {CodeWriter.Check.HeredocTestDescriptionBreaks, []},
          {CodeWriter.Check.LiteralHeadPattern, []},
          {CodeWriter.Check.MapUpdateIdiom, []},
          {CodeWriter.Check.MaybePrefix, [files: %{excluded: [~r"/test/"]}]},
          {CodeWriter.Check.MixedExtraction, []},
          {CodeWriter.Check.MultiClauseHeadExtraction, []},
          {CodeWriter.Check.NamedCallbackParameters, [files: %{excluded: [~r"/test/"]}]},
          {CodeWriter.Check.NegatedCondition, []},
          {CodeWriter.Check.NestedCalls, []},
          {CodeWriter.Check.NestedConditional, []},
          {CodeWriter.Check.NoBlankLineBetweenClauses, []},
          {CodeWriter.Check.OtherAppAlias, []},
          {CodeWriter.Check.OtherAppPrefix, [files: %{excluded: [~r"/test/"]}]},
          {CodeWriter.Check.PipeLinePerCall, []},
          {CodeWriter.Check.PublicFunctionDoc, [files: %{excluded: [~r"/test/", ~r"\.exs$"]}]},
          {CodeWriter.Check.RepeatedHeadBinding, []},
          {CodeWriter.Check.SameNameDifferentStructs, []},
          {CodeWriter.Check.SetupReturnValue, []},
          {CodeWriter.Check.SingleLineTestDescription, []},
          {CodeWriter.Check.SpecPerDefaultArity, [files: %{excluded: [~r"/test/"]}]},
          {CodeWriter.Check.SubjectAlias, []},
          {CodeWriter.Check.SubjectCallInAssertion, []},
          {CodeWriter.Check.TestDataAttribute, []},
          {CodeWriter.Check.TestDescription, []},
          {CodeWriter.Check.TypeParentheses, [files: %{excluded: [~r"/test/"]}]},
          {CodeWriter.Check.UnmatchedStructReturn, [files: %{excluded: [~r"/test/"]}]},
          {CodeWriter.Check.UnmatchedStructUpdate, [files: %{excluded: [~r"/test/"]}]},
          {CodeWriter.Check.VariantVariableName, []},
          {CodeWriter.Check.WordListSigil, []},
          {Credo.Check.Readability.AliasAs, [files: %{excluded: [~r"/test/"]}]},
          {Credo.Check.Readability.ImplTrue, []},
          # The repo's own limit: `make credo` fails in CI on a longer line, and `mix format` does
          # not break every line (a long `Module.function(` call, a test context after a heredoc).
          {Credo.Check.Readability.MaxLineLength, [max_length: 98]},
          {Credo.Check.Readability.MultiAlias, []},
          {Credo.Check.Readability.SinglePipe, []},
          {Credo.Check.Refactor.MapMap, []}
        ]
      }
    },
    # check_file.sh runs this one on the HEAD version of a file, to find the functions whose
    # style or name the change must keep.
    %{
      name: "head",
      strict: true,
      checks: %{
        enabled: [
          {CodeWriter.Check.LiteralHeadPattern, [one_argument: true]},
          {CodeWriter.Check.MaybePrefix, []},
          {CodeWriter.Check.OtherAppPrefix, []},
          {CodeWriter.Check.RepeatedHeadBinding, []}
        ]
      }
    }
  ]
}
