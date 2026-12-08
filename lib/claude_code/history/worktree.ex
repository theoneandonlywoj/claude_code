# Git worktree discovery for session history scanning.
#
# Discovers all git worktree paths for a directory, enabling session listing
# that spans worktree boundaries.
defmodule ClaudeCode.History.Worktree do
  @moduledoc false

  @doc """
  Lists git worktree paths for the repository containing `directory`.

  Returns absolute paths, including worktrees git reports as prunable (their
  directories are gone, but their session history may still exist). Returns
  `[]` if `directory` is not an existing directory, git is unavailable or
  fails, or the directory is not in a git repository: worktree scanning is
  best-effort, so failures are absorbed here rather than surfaced to callers.

  Uses NUL-terminated porcelain output (`-z`, git >= 2.36) so paths containing
  newlines or leading/trailing whitespace are returned verbatim. On older git
  the flag is rejected and this returns `[]`.
  """
  @spec list_paths(Path.t()) :: [Path.t()]
  def list_paths(directory) do
    if File.dir?(directory) do
      run_git(directory)
    else
      []
    end
  end

  defp run_git(directory) do
    case System.cmd("git", ["worktree", "list", "--porcelain", "-z"], cd: directory, stderr_to_stdout: true) do
      {output, 0} -> parse_porcelain(output)
      _ -> []
    end
  rescue
    # git missing from PATH (:enoent) or the directory vanished between the
    # File.dir?/1 check and the spawn.
    _ -> []
  end

  @doc false
  @spec parse_porcelain(String.t()) :: [Path.t()]
  def parse_porcelain(output) do
    output
    |> String.split(<<0>>)
    |> Enum.flat_map(fn
      "worktree " <> path when path != "" -> [path]
      _ -> []
    end)
  end
end
