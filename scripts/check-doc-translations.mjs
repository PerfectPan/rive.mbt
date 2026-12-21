import { runDocTranslations } from "@perfectpan/lint-config/doc-translations";

process.exitCode = runDocTranslations(
  {
    sources: ["README.md", "rive/README.md", "docs/**/*.md"],
    translations: ["README.zh-CN.md", "rive/README.zh-CN.md", "docs/**/*.zh-CN.md"],
    exclude: ["docs/AGENTS.md", "docs/README.md", "docs/plans/**"],
    translationOf: (path) => path.replace(/\.md$/, ".zh-CN.md"),
  },
  process.argv.slice(2)
);
