defmodule ClaudeCode.History.WorktreeTest do
  use ExUnit.Case, async: true

  alias ClaudeCode.History.Worktree

  @moduletag :history
  @moduletag :tmp_dir

  defp git!(args, dir) do
    {out, 0} = System.cmd("git", args, cd: dir, stderr_to_stdout: true)
    out
  end

  # Resolve symlinks (e.g. macOS /var -> /private/var) so assertions compare
  # against the paths git reports.
  defp real!(path), do: ["rev-parse", "--show-toplevel"] |> git!(path) |> String.trim()

  defp init_repo!(tmp_dir) do
    main = Path.join(tmp_dir, "main")
    File.mkdir_p!(main)
    git!(["init", "-q"], main)
    git!(["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "init"], main)
    main
  end

  defp add_worktree!(main, path, branch) do
    git!(["worktree", "add", "-q", "-b", branch, path], main)
    path
  end

  describe "list_paths/1" do
    test "returns paths for a git repository" do
      paths = Worktree.list_paths(File.cwd!())
      # At minimum, the main worktree should be returned
      assert [_ | _] = paths
    end

    # ExUnit's @tmp_dir lives inside this repo, so use the system temp dir.
    test "returns empty list for non-git directory" do
      assert Worktree.list_paths(System.tmp_dir!()) == []
    end

    test "returns empty list for non-existent directory" do
      assert Worktree.list_paths("/nonexistent/path/that/does/not/exist") == []
    end

    test "returns empty list when given a regular file", %{tmp_dir: tmp_dir} do
      file = Path.join(tmp_dir, "afile")
      File.write!(file, "")
      assert Worktree.list_paths(file) == []
    end

    test "lists the main checkout and linked worktrees from a subdirectory", %{tmp_dir: tmp_dir} do
      main = init_repo!(tmp_dir)
      add_worktree!(main, Path.join(tmp_dir, "wt"), "wt")
      sub = Path.join(main, "sub")
      File.mkdir_p!(sub)

      root = real!(main)
      assert Worktree.list_paths(sub) == [root, Path.join(Path.dirname(root), "wt")]
    end

    test "preserves spaces, trailing whitespace, newlines and unicode in paths", %{tmp_dir: tmp_dir} do
      main = init_repo!(tmp_dir)
      names = ["with space", "trailing ", "new\nline", "zażółć"]

      names
      |> Enum.with_index()
      |> Enum.each(fn {name, i} -> add_worktree!(main, Path.join(tmp_dir, name), "b#{i}") end)

      base = main |> real!() |> Path.dirname()
      paths = Worktree.list_paths(main)

      for name <- names do
        assert Path.join(base, name) in paths
      end
    end

    test "includes prunable worktrees whose directory was deleted", %{tmp_dir: tmp_dir} do
      main = init_repo!(tmp_dir)
      gone = add_worktree!(main, Path.join(tmp_dir, "gone"), "gone")
      File.rm_rf!(gone)

      base = main |> real!() |> Path.dirname()
      assert Path.join(base, "gone") in Worktree.list_paths(main)
    end
  end

  describe "parse_porcelain/1" do
    test "extracts worktree paths from NUL-terminated records" do
      output =
        "worktree /repo\0HEAD abc\0branch refs/heads/main\0\0" <>
          "worktree /repo.git\0bare\0\0" <>
          "worktree /gone\0HEAD abc\0detached\0prunable gitdir file points to non-existent location\0\0"

      assert Worktree.parse_porcelain(output) == ["/repo", "/repo.git", "/gone"]
    end

    test "returns empty list for empty output" do
      assert Worktree.parse_porcelain("") == []
    end
  end
end
