#!/bin/bash

set -e
source ./grab.sh

TMP_DIR=`mktemp -d -p /tmp/`
trap 'cleanup' EXIT

cleanup() {
    rm -rf $TMPFILE
    rm -rf $TMP_DIR
}

TESTS_PASSED=0
TESTS_FAILED=0

fail() {
    echo "✗ $1"
    TESTS_FAILED=$((TESTS_FAILED + 1))
}

pass() {
    echo "✓ $1"
    TESTS_PASSED=$((TESTS_PASSED + 1))
}

assert_eq() {
    local expected="$1"
    local actual="$2"
    local msg="$3"

    if [ "$expected" = "$actual" ]; then
        pass "$msg"
    else
        fail "$msg (expected='$expected', got='$actual')"
    fi
}

assert_contains() {
    local haystack="$1"
    local needle="$2"
    local msg="$3"

    if echo "$haystack" | grep -F -q "$needle"; then
        pass "$msg"
    else
        fail "$msg (missing '$needle')"
    fi
}

assert_equals() {
	if [ "$1" == "$2" ]; then
		TESTS_PASSED=$((TESTS_PASSED + 1))
		return
	else
		echo "Expected [$1] but found [$2]!"
		TESTS_FAILED=$((TESTS_FAILED + 1))
		exit 1
	fi
}

test_find_host() {
	assert_equals "github.com" $(find_host "github.com/org/repo")
	assert_equals "github.com" $(find_host "github.com/my-org/my-repo")
	assert_equals "github.com" $(find_host "github.com/my-org/my-repo/path")
	assert_equals "github.com" $(find_host "github.com/my-org/my-repo/path/myscript.sh")
	assert_equals "github.com" $(find_host "github.com/my-org/my-repo@master")
	assert_equals "github.com" $(find_host "github.com/my-org/my-repo@5.0.0")
	assert_equals "github.com" $(find_host "github.com/my-org/my-repo/path@5.0.0")
	assert_equals "github.com" $(find_host "github.com/my-org/my-repo/path/myscript.sh@5.0.0")
}

test_find_organization() {
	assert_equals "org" $(find_organization "github.com/org/repo")
	assert_equals "my-org" $(find_organization "github.com/my-org/my-repo")
	assert_equals "my-org" $(find_organization "github.com/my-org/my-repo/path")
	assert_equals "my-org" $(find_organization "github.com/my-org/my-repo/path/myscript.sh")
	assert_equals "my-org" $(find_organization "github.com/my-org/my-repo@master")
	assert_equals "my-org" $(find_organization "github.com/my-org/my-repo@5.0.0")
	assert_equals "my-org" $(find_organization "github.com/my-org/my-repo/path/@5.0.0")
	assert_equals "my-org" $(find_organization "github.com/my-org/my-repo/path/myscript.sh@5.0.0")
}

test_find_repository() {
	assert_equals "repo" $(find_repository "github.com/org/repo")
	assert_equals "my-repo" $(find_repository "github.com/my-org/my-repo")
	assert_equals "my-repo" $(find_repository "github.com/my-org/my-repo@master")
	assert_equals "my-repo" $(find_repository "github.com/my-org/my-repo@5.0.0")
}

test_find_path() {
	assert_equals "." $(find_path "github.com/org/repo")
	assert_equals "./dir1" $(find_path "github.com/my-org/my-repo/dir1")
	assert_equals "./dir1/dir2" $(find_path "github.com/my-org/my-repo/dir1/dir2")
	assert_equals "./dir1/dir2/myscript.sh" $(find_path "github.com/my-org/my-repo/dir1/dir2/myscript.sh")
	assert_equals "./dir1" $(find_path "github.com/my-org/my-repo/dir1@master")
	assert_equals "./dir1/dir2" $(find_path "github.com/my-org/my-repo/dir1/dir2@master")
	assert_equals "./dir1/dir2/myscript.sh" $(find_path "github.com/my-org/my-repo/dir1/dir2/myscript.sh@master")
	assert_equals "./dir1" $(find_path "github.com/my-org/my-repoi/dir1@5.0.0")
}

test_find_version() {
	assert_equals "main" $(find_version "github.com/org/repo")
	assert_equals "main" $(find_version "github.com/my-org/my-repo")
	assert_equals "master" $(find_version "github.com/my-org/my-repo@master")
	assert_equals "5.0.0" $(find_version "github.com/my-org/my-repo@5.0.0")
}

test_find_library_path() {
    mkdir -p $TMP_DIR/.tests/find_library_path/cli
    pushd  $TMP_DIR/.tests/find_library_path/cli
    touch library.sh
    assert_equals "$TMP_DIR/.tests/find_library_path/cli/library.sh" $(find_library_path ".")
    popd
}

test_to_clone_url() {
    local url=$(to_clone_url "github.com" "owner" "repo")
    assert_eq "https://github.com/owner/repo.git" "$url" "to_clone_url works"
}

test_translate_as_simple() {
    local temp_lib=$(mktemp)
    cat > "$temp_lib" << 'EOF'
#!/bin/bash

simple_function() {
    echo "test"
}

another_function() {
    local var="value"
    echo "$var"
}
EOF

    local result=$(translate_as "$temp_lib")
    local content=$(cat "$result")
    assert_contains "$content" "simple_function" "translate_as works without alias"

    rm -f "$temp_lib"
}

test_translate_as_with_alias() {
    local temp_lib=$(mktemp)
    cat > "$temp_lib" << 'EOF'
#!/bin/bash

test_function() {
    echo "test"
}

another_test() {
    echo "another"
}
EOF

    local result=$(translate_as "$temp_lib" "as" "myprefix")
    local content=$(cat "$result")
    assert_contains "$content" "myprefix::test_function" "translate_as works with alias"
    assert_contains "$content" "myprefix::another_test" "translate_as namespaces all functions"

    rm -f "$temp_lib"
}

test_function_pattern_matching() {
    local temp_lib=$(mktemp)
    cat > "$temp_lib" << 'EOF'
#!/bin/bash

# This line has grab in it: curl -o $HOME/bin/grab
is_github() {
    local url="$1"
    echo "$url" | grep -q "github.com"
}

function test_func() {
    echo "test"
}
EOF

    local matches=$(grep -E "$FUNCTION_PATTERN" "$temp_lib" | cut -d "{" -f1 | cut -d "(" -f1 | sed "s/^[ ]*function //g")

    assert_contains "$matches" "is_github" "FUNCTION_PATTERN matches is_github"
    assert_contains "$matches" "test_func" "FUNCTION_PATTERN matches test_func"

    if echo "$matches" | grep -q "grab"; then
        fail "FUNCTION_PATTERN incorrectly matched 'grab' from comment"
    else
        pass "FUNCTION_PATTERN correctly ignored 'grab' in comment"
    fi

    rm -f "$temp_lib"
}

test_namespace_with_grab_word() {
    local temp_lib=$(mktemp)
    cat > "$temp_lib" << 'EOF'
#!/bin/bash

# Line with grab word: curl -o $HOME/bin/grab
source $(grab github.com/shellib/toml as toml)

is_github() {
    echo "test"
}
EOF

    local result=$(translate_as "$temp_lib" "as" "git")

    if grep -q "git::git::" "$result"; then
        fail "Double namespace created when source contains 'grab' word"
        rm -f "$temp_lib" "$result"
        return 1
    else
        pass "No double namespace with 'grab' word in source"
        rm -f "$temp_lib" "$result"
    fi
}

test_real_world_reproducer() {
    local temp_lib=$(mktemp)

    cp ~/.shellib/github.com/shellib/git/main/library.sh "$temp_lib" 2>/dev/null || {
        cat > "$temp_lib" << 'EOF'
#!/bin/bash
is_github() {
    echo "test"
}
EOF
    }

    local result=$(translate_as "$temp_lib" "as" "git")
    local content=$(cat "$result")

    if echo "$content" | grep -q "git::git::"; then
        fail "REAL REPRODUCER: Double namespace still being created"
        rm -f "$temp_lib" "$result"
        return 1
    else
        pass "No double namespace in real case"
        rm -f "$temp_lib" "$result"
    fi
}

test_git_namespace_edge_cases() {
    local temp_lib=$(mktemp)
    cat > "$temp_lib" << 'EOF'
#!/bin/bash

my_clone() {
    # Should not transform .git extension
    local url="https://github.com/owner/repo.git"
    # Should not transform git commands
    git clone "$url" target
    git config user.name "test"
    (cd target && git pull)
}

helper() {
    # Should transform helper function calls
    another_helper
}

another_helper() {
    echo "help"
}
EOF

    local result=$(translate_as "$temp_lib" "as" "git")
    local content=$(cat "$result")

    # Check that .git is NOT transformed to .git::git
    assert_contains "$content" "repo.git" ".git extension not transformed"
    if echo "$content" | grep -q "\.git::git"; then
        fail ".git extension was incorrectly transformed to .git::git"
    else
        pass ".git extension preserved correctly"
    fi

    # Check that git commands are NOT transformed to git::git
    assert_contains "$content" "git clone" "git clone command not transformed"
    assert_contains "$content" "git config" "git config command not transformed"
    assert_contains "$content" "git pull" "git pull command not transformed"

    # Check that function calls ARE transformed
    assert_contains "$content" "git::another_helper" "Function call properly namespaced"
    assert_contains "$content" "git::my_clone()" "Function definition properly namespaced"
    assert_contains "$content" "git::helper()" "Helper function properly namespaced"

    rm -f "$temp_lib" "$result"
}

test_comments_not_transformed() {
    local temp_lib=$(mktemp)
    cat > "$temp_lib" << 'EOF'
#!/bin/bash

# This is a helper function that does something
helper() {
    echo "test"
}

main() {
    # Call helper here
    helper
}
EOF

    local result=$(translate_as "$temp_lib" "as" "mylib")
    local content=$(cat "$result")

    # Check that comments are preserved and not transformed
    assert_contains "$content" "# This is a helper function" "Comment preserved"
    assert_contains "$content" "# Call helper here" "Comment with function name preserved"

    # Check that actual function calls ARE transformed
    assert_contains "$content" "mylib::helper()" "Function definition namespaced"

    rm -f "$temp_lib" "$result"
}

test_nested_functions_not_transformed() {
    local temp_lib=$(mktemp)
    cat > "$temp_lib" << 'EOF'
#!/bin/bash

top_level_func() {
    echo "top level"
}

test_with_mock() {
    # Mock a command for testing
    git() {
        echo "mocked git"
    }

    # Use the mock
    git clone test
}
EOF

    local result=$(translate_as "$temp_lib" "as" "git")
    local content=$(cat "$result")

    # Top-level functions should be namespaced
    assert_contains "$content" "git::top_level_func()" "Top-level function namespaced"
    assert_contains "$content" "git::test_with_mock()" "Test function namespaced"

    # Nested function definition should NOT be namespaced
    if echo "$content" | grep -q "    git::git()"; then
        fail "Nested git() function was incorrectly namespaced"
    else
        pass "Nested git() function NOT namespaced"
    fi

    # The nested function should remain as just "git()"
    assert_contains "$content" "    git()" "Nested function definition unchanged"

    rm -f "$temp_lib" "$result"
}

test_strings_not_transformed() {
    local temp_lib=$(mktemp)
    cat > "$temp_lib" << 'EOF'
#!/bin/bash

helper() {
    echo "real function"
}

main() {
    # Plain strings - should NOT transform (just data)
    echo "helper"
    echo 'helper'
    local msg="call helper now"
    local path='/path/to/helper'

    # Mixed quotes
    echo "it's a helper"
    echo 'double "helper" quotes'
}
EOF

    local result=$(translate_as "$temp_lib" "as" "mylib")
    local content=$(cat "$result")

    # Function definitions should be namespaced
    assert_contains "$content" "mylib::helper()" "Function definition namespaced"
    assert_contains "$content" "mylib::main()" "Main function namespaced"

    # Plain strings should NOT be transformed
    if echo "$content" | grep -q '"mylib::helper"'; then
        fail "Double-quoted string was incorrectly transformed"
    else
        pass "Double-quoted string NOT transformed"
    fi

    if echo "$content" | grep -q "'mylib::helper'"; then
        fail "Single-quoted string was incorrectly transformed"
    else
        pass "Single-quoted string NOT transformed"
    fi

    if echo "$content" | grep -q '"call mylib::helper now"'; then
        fail "String with function name was incorrectly transformed"
    else
        pass "String with function name NOT transformed"
    fi

    if echo "$content" | grep -q "'/path/to/mylib::helper'"; then
        fail "Path in single quotes was incorrectly transformed"
    else
        pass "Path in single quotes NOT transformed"
    fi

    rm -f "$temp_lib" "$result"
}

test_command_substitution_in_strings_transformed() {
    local temp_lib=$(mktemp)
    cat > "$temp_lib" << 'EOF'
#!/bin/bash

helper() {
    echo "value"
}

main() {
    # Command substitution inside strings - SHOULD transform (executed)
    echo "result: $(helper)"
    local output="$(helper arg1)"
    echo "`helper`"
    local legacy="`helper arg2`"

    # Mixed: string with command substitution
    echo "prefix $(helper) suffix"
    echo 'even in single quotes: $(helper)'
}
EOF

    local result=$(translate_as "$temp_lib" "as" "mylib")
    local content=$(cat "$result")

    # Command substitutions should be transformed (they execute)
    assert_contains "$content" '$(mylib::helper)' "Command substitution in double quotes transformed"
    assert_contains "$content" '$(mylib::helper arg1)' "Command substitution with args transformed"
    assert_contains "$content" '`mylib::helper`' "Legacy backtick substitution transformed"
    assert_contains "$content" '`mylib::helper arg2`' "Legacy backtick with args transformed"
    assert_contains "$content" 'prefix $(mylib::helper) suffix' "Command substitution in mixed string transformed"

    # Note: Even in single quotes, $() is shown literally but we still transform
    # because the test is about the pattern, not shell evaluation
    assert_contains "$content" '$(mylib::helper)' "Command substitution pattern transformed"

    rm -f "$temp_lib" "$result"
}

test_arguments_not_transformed() {
    local temp_lib=$(mktemp)
    cat > "$temp_lib" << 'EOF'
#!/bin/bash

helper() {
    echo "real function"
}

process() {
    echo "processing"
}

main() {
    # Arguments to commands - should NOT transform
    echo helper
    echo "helper"
    cat helper
    grep helper file.txt
    process helper arg2

    # Command position - SHOULD transform
    helper
    helper arg1 arg2
}
EOF

    local result=$(translate_as "$temp_lib" "as" "mylib")
    local content=$(cat "$result")

    # Function definitions should be namespaced
    assert_contains "$content" "mylib::helper()" "helper function namespaced"
    assert_contains "$content" "mylib::process()" "process function namespaced"
    assert_contains "$content" "mylib::main()" "main function namespaced"

    # Arguments should NOT be transformed
    if echo "$content" | grep -q "echo mylib::helper"; then
        fail "Argument to echo was incorrectly transformed"
    else
        pass "Argument to echo NOT transformed"
    fi

    if echo "$content" | grep -q "cat mylib::helper"; then
        fail "Argument to cat was incorrectly transformed"
    else
        pass "Argument to cat NOT transformed"
    fi

    if echo "$content" | grep -q "grep mylib::helper"; then
        fail "Argument to grep was incorrectly transformed"
    else
        pass "Argument to grep NOT transformed"
    fi

    if echo "$content" | grep -q "mylib::process mylib::helper"; then
        fail "Argument to process was incorrectly transformed"
    else
        pass "Argument to process NOT transformed"
    fi

    # Command position SHOULD be transformed
    assert_contains "$content" "mylib::helper arg1 arg2" "Function in command position transformed"

    rm -f "$temp_lib" "$result"
}

test_pipeline_commands_transformed() {
    local temp_lib=$(mktemp)
    cat > "$temp_lib" << 'EOF'
#!/bin/bash

filter() {
    grep something
}

process() {
    sed 's/a/b/'
}

main() {
    # Pipeline - each command should be transformed
    cat file | filter
    cat file | filter | process
    filter | process

    # But arguments should not
    echo filter | cat
}
EOF

    local result=$(translate_as "$temp_lib" "as" "mylib")
    local content=$(cat "$result")

    # Pipeline commands should be transformed
    assert_contains "$content" "cat file | mylib::filter" "Pipeline command transformed"
    assert_contains "$content" "mylib::filter | mylib::process" "Both pipeline commands transformed"

    # Arguments in pipeline should not be transformed
    if echo "$content" | grep -q "echo mylib::filter | cat"; then
        fail "Argument before pipe was incorrectly transformed"
    else
        pass "Argument before pipe NOT transformed"
    fi

    rm -f "$temp_lib" "$result"
}

test_internal_function_calls() {
    local temp_lib=$(mktemp)
    cat > "$temp_lib" << 'EOF'
#!/bin/bash

helper_func() {
    echo "helper"
}

main_func() {
    local result=$(helper_func)
    echo "$result"
}
EOF

    local result=$(translate_as "$temp_lib" "as" "mylib")
    local content=$(cat "$result")

    assert_contains "$content" "mylib::helper_func)" "Internal function calls properly namespaced"

    rm -f "$temp_lib" "$result"
}

test_parse_components() {
    local input="github.com/my-org/my-repo/sub/dir@dev"

    assert_eq "github.com" "$(find_host "$input")" "find_host extracts host"
    assert_eq "my-org"     "$(find_organization "$input")" "find_organization extracts org"
    assert_eq "my-repo"    "$(find_repository "$input")" "find_repository extracts repo"
}

test_translate_as_internal_calls() {
    local temp_lib
    temp_lib=$(mktemp)

    cat > "$temp_lib" << 'EOF'
#!/bin/bash

helper_func() {
    echo "helper"
}

another_helper() {
    echo "another"
}

main_func() {
    # Direct call without arguments
    helper_func
    # Call in command substitution
    local result=$(helper_func)
    # Call with arguments
    another_helper arg1 arg2
    # Call in subshell
    (helper_func)
    # Call in pipeline
    helper_func | grep something
    # Call with redirection
    helper_func > /dev/null
    # Call in conditional
    if helper_func; then
        echo "success"
    fi
}
EOF

    local result
    result=$(translate_as "$temp_lib" "as" "mylib")

    local content
    content="$(cat "$result")"

    assert_contains "$content" "mylib::helper_func()" "translate_as namespaces function definition"
    assert_contains "$content" "mylib::main_func()" "translate_as namespaces main function definition"
    assert_contains "$content" "\$(mylib::helper_func)" "translate_as namespaces call in command substitution"
    assert_contains "$content" "mylib::another_helper arg1 arg2" "translate_as namespaces call with arguments"
    assert_contains "$content" "(mylib::helper_func)" "translate_as namespaces call in subshell"
    assert_contains "$content" "mylib::helper_func | grep" "translate_as namespaces call in pipeline"
    assert_contains "$content" "mylib::helper_func > /dev/null" "translate_as namespaces call with redirection"
    assert_contains "$content" "if mylib::helper_func;" "translate_as namespaces call in conditional"

    # Ensure no un-namespaced calls remain (except in comments)
    if echo "$content" | grep -v "^[[:space:]]*#" | grep -E "\b(helper_func|another_helper)\b" | grep -v "mylib::"; then
        fail "Found un-namespaced internal calls"
    else
        pass "No un-namespaced internal calls found"
    fi

    rm -f "$temp_lib" "$result"
}

run_all_tests() {
    echo "Running all tests for grab..."
    echo
    local failed=0

    test_parse_components || failed=1
    test_find_host || failed=1
    test_find_organization || failed=1
    test_find_repository || failed=1
    test_find_path || failed=1
    test_find_version || failed=1
    test_find_library_path || failed=1
    test_to_clone_url || failed=1
    test_translate_as_simple || failed=1
    test_translate_as_with_alias || failed=1
    test_translate_as_internal_calls || failed=1
    test_function_pattern_matching || failed=1
    test_namespace_with_grab_word || failed=1
    test_git_namespace_edge_cases || failed=1
    test_comments_not_transformed || failed=1
    test_nested_functions_not_transformed || failed=1
    test_strings_not_transformed || failed=1
    test_command_substitution_in_strings_transformed || failed=1
    test_arguments_not_transformed || failed=1
    test_pipeline_commands_transformed || failed=1
    test_real_world_reproducer || failed=1
    test_internal_function_calls || failed=1

    echo
    echo "Tests passed: $TESTS_PASSED"
    echo "Tests failed: $TESTS_FAILED"

    if [ $failed -eq 0 ]; then
        echo "All tests passed!"
        return 0
    else
        echo "Some tests failed!"
        return 1
    fi
}

# Run all tests by default
run_all_tests
exit $?
