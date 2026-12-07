# Working on Sprout Idle Garden

Give parallel contributors distinct areas of the codebase and have one person integrate the changes. Run the local preflight before pushing. Use `ruby tools/preflight.rb accounts/email` for an email sign-in change and `ruby tools/preflight.rb full` for changes spanning release checks. If integration tests are blocked locally, tell Wasif which checks ran and what still needs verification before promoting the change to `main`.

After pushing, give Wasif the commit and the GitHub Actions link. Ask him to confirm the build passed or share the first failing step. Leave hosted build monitoring to him unless he asks you to take it over.
