#!/bin/bash


LIBFILE_NAME="library.sh"

HOST_REGEX="[a-zA-Z0-9_\.]+"
ORG_REGEX="[a-zA-Z0-9_\-]+"
REPO_REGEX="[a-zA-Z0-9_\-]+"
PATH_REGEX="[a-zA-Z0-9_\.\-\/]*"
VERSION_REGEX="[a-zA-Z0-9\.\-]+"

FUNCTION_PATTERN='^[[:space:]]*([[:alnum:]_]+[[:space:]]*\(\)|function[[:space:]]+[[:alnum:]_]+)'

FULL_REGEX="($HOST_REGEX)\/($ORG_REGEX)\/($REPO_REGEX)($PATH_REGEX)?([@]$VERSION_REGEX)?"

#
# Converts a string of the format pointed bellow to an actual git url.
# <host>/<organization>/<repository>@<branch>
#
to_clone_url() {
    echo "https://$1/$2/$3.git"
}

find_host() {
    echo $1 | sed -E "s/$FULL_REGEX/\1/"
}

find_organization() {
    echo $1 | sed -E "s/$FULL_REGEX/\2/"
}

find_repository() {
    echo $1 | sed -E "s/$FULL_REGEX/\3/"
}

find_path() {
    echo -n "."
    echo $1 | sed -E "s/$FULL_REGEX/\4/"
}

find_version() {
    local version=`echo $1 | awk -F "@" '{print $NF}'`
    if [ "$version" == "$1" ]; then
        echo "main"
    elif [ -z "$version" ]; then
        echo "main"
    else
        echo $version
    fi
}

find_library_path() {
    local path=$1
    local filename=$LIBFILE_NAME;

    if [ -f $path ]; then
        filename=$(echo $path | awk -F "/" '{print $NF}')
        path=$(dirname $path)
    fi

    pushd $path
    if [ -f "$filename" ]; then
        realpath $filename
    fi
    popd
}

find_default_branch() {
    local clone_url=$1
    local default_branch=$(git ls-remote --symref $clone_url HEAD 2>/dev/null | grep "^ref:" | cut -f2 | cut -d'/' -f3)
    
    if [ -z "$default_branch" ]; then
        # Fallback to master if we can't determine the default branch
        echo "master"
    else
        echo "$default_branch"
    fi
}

translate_as() {
    local script=$1
    local prefix=""
    local separator=""
    local source=`basename $script | cut -d "." -f1`
    local dir=`dirname $script`
    local target="$script"

    local tmp_dir=$(mktemp -d /tmp/grab-alias.XXXXXXXX)
    local tmp_source=$tmp_dir/source.sh
    local tmp_target=$tmp_dir/target.sh

    local needs_normalization=`grep -E $FUNCTION_PATTERN $script | grep "^__"`


    #If an alias has been specified....
    if [ "$2" == "as" ] && [ -n "$3" ]; then
        prefix=$3
        separator="::"
        mkdir -p $dir/.alias/$source
        target="$dir/.alias/${source}/$prefix.sh"
    elif [ -n "$needs_normalization" ]; then
        mkdir -p $dir/.normalized
        target="$dir/.normalized/${source}.sh"
    fi

    cp $script $tmp_source
    cp $script $tmp_target

    # Only apply namespace transformation if we have a prefix
    if [ -n "$prefix" ] && [ -n "$separator" ]; then
        # Get all function definitions, excluding those that already have any namespace
        local functions=$(grep -E $FUNCTION_PATTERN $tmp_source | grep -v "::" | cut -d "{" -f1 | cut -d "(" -f1 | sed "s/^[ ]*function //g")
        
        # Create a list of functions to actually transform (exclude those already namespaced)
        local to_transform=""
        for func in $functions; do
            # Skip if function already has any namespace (contains ::)
            if ! grep -q "::.*$func" $tmp_source; then
                to_transform="$to_transform $func"
            fi
        done
        
        # Apply transformations to each function
        for func in $to_transform; do
            # Replace function definitions and calls with proper namespace
            sed -i "s/\b$func(/${prefix}${separator}$func(/g" $tmp_source
            sed -i "s/^[[:space:]]*$func()/${prefix}${separator}$func()/g" $tmp_source
            
            # Handle normalization for functions with __ prefix  
            local normalized=`echo $func | sed "s/^__//g"`
            if [ "$normalized" != "$func" ]; then
                sed -i "s/$prefix$separator$func/$prefix$separator$normalized/g" $tmp_source
            fi
        done
        
        cp $tmp_source $tmp_target
    fi

    cp $tmp_target $target
    echo $target
}


# Utils
pushd () {
    command pushd "$@" > /dev/null
}

popd () {
    command popd "$@" > /dev/null
}

do_grab() {
    # Command execution
    local host=$(find_host $1)
    local organization=$(find_organization $1)
    local repository=$(find_repository $1)
    local requested_version=$(find_version $1)
    local path=$(find_path $1)
    local clone_url=$(to_clone_url $host $organization $repository)

    local shellib_home=${SHELLIB_HOME:=$HOME/.shellib}

    # If no specific version was requested (defaults to "master"), detect the actual default branch
    local version=$requested_version
    if [ "$requested_version" == "master" ]; then
        local actual_version=$(echo $1 | awk -F "@" '{print $NF}')
        if [ "$actual_version" == "$1" ] || [ -z "$actual_version" ]; then
            # No version was specified, detect the default branch
            version=$(find_default_branch $clone_url)
        fi
    fi

    mkdir -p $shellib_home/$host/$organization/$repository
    pushd $shellib_home/$host/$organization/$repository

    if [ -d $version ]; then
        pushd $version
        # Update default branches (master or main) with latest changes
        local default_branch=$(find_default_branch $clone_url)
        if [ "$default_branch" == "$version" ]; then
            git pull --rebase origin $version > /dev/null 2> /dev/null
        fi
        translate_as $(find_library_path $path) $2 $3
        popd
    else
        #Clone the repository
        git clone -b $version --single-branch $clone_url $shellib_home/$host/$organization/$repository/$version > /dev/null 2> /dev/null
        pushd $version
        translate_as $(find_library_path $path) $2 $3
        popd
    fi
}

# Test functions
test_find_host() {
    local host=$(find_host "github.com/owner/repo")
    if [ "$host" = "github.com" ]; then
        echo "✓ find_host works"
        return 0
    else
        echo "✗ find_host failed, got: '$host'"
        return 1
    fi
}

test_find_organization() {
    local org=$(find_organization "github.com/testorg/testrepo")
    if [ "$org" = "testorg" ]; then
        echo "✓ find_organization works"
        return 0
    else
        echo "✗ find_organization failed, got: '$org'"
        return 1
    fi
}

test_find_repository() {
    local repo=$(find_repository "github.com/testorg/testrepo")
    if [ "$repo" = "testrepo" ]; then
        echo "✓ find_repository works"
        return 0
    else
        echo "✗ find_repository failed, got: '$repo'"
        return 1
    fi
}

test_find_path() {
    local path=$(find_path "github.com/owner/repo/path/to/file")
    if [ "$path" = "./path/to/file" ]; then
        echo "✓ find_path works"
        return 0
    else
        echo "✗ find_path failed, got: '$path'"
        return 1
    fi
}

test_find_version() {
    local version1=$(find_version "github.com/owner/repo@v1.0")
    if [ "$version1" = "v1.0" ]; then
        echo "✓ find_version works with explicit version"
    else
        echo "✗ find_version failed with version, got: '$version1'"
        return 1
    fi
    
    local version2=$(find_version "github.com/owner/repo")
    if [ "$version2" = "main" ]; then
        echo "✓ find_version defaults to main"
        return 0
    else
        echo "✗ find_version failed default, got: '$version2'"
        return 1
    fi
}

test_to_clone_url() {
    local url=$(to_clone_url "github.com" "owner" "repo")
    if [ "$url" = "https://github.com/owner/repo.git" ]; then
        echo "✓ to_clone_url works"
        return 0
    else
        echo "✗ to_clone_url failed, got: '$url'"
        return 1
    fi
}

test_translate_as_simple() {
    # Create a temporary test library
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
    
    # Test without alias
    local result=$(translate_as "$temp_lib")
    if [ -f "$result" ] && grep -q "simple_function" "$result"; then
        echo "✓ translate_as works without alias"
    else
        echo "✗ translate_as failed without alias"
        rm -f "$temp_lib"
        return 1
    fi
    
    rm -f "$temp_lib"
    return 0
}

test_translate_as_with_alias() {
    # Create a temporary test library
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
    
    # Test with alias
    local result=$(translate_as "$temp_lib" "as" "myprefix")
    if [ -f "$result" ] && grep -q "myprefix::test_function" "$result"; then
        echo "✓ translate_as works with alias"
    else
        echo "✗ translate_as failed with alias"
        rm -f "$temp_lib"
        return 1
    fi
    
    # Test that functions are properly namespaced
    if grep -q "myprefix::another_test" "$result"; then
        echo "✓ translate_as namespaces all functions"
    else
        echo "✗ translate_as failed to namespace all functions"
        rm -f "$temp_lib"
        return 1
    fi
    
    rm -f "$temp_lib"
    return 0
}

test_function_pattern_matching() {
    # Test what FUNCTION_PATTERN actually matches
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
    
    if echo "$matches" | grep -q "is_github" && echo "$matches" | grep -q "test_func"; then
        echo "✓ FUNCTION_PATTERN correctly matches function definitions"
    else
        echo "✗ FUNCTION_PATTERN failed to match functions: $matches"
        rm -f "$temp_lib"
        return 1
    fi
    
    if echo "$matches" | grep -q "grab"; then
        echo "✗ FUNCTION_PATTERN incorrectly matched 'grab' from comment"
        rm -f "$temp_lib"
        return 1
    else
        echo "✓ FUNCTION_PATTERN correctly ignored 'grab' in comment"
    fi
    
    rm -f "$temp_lib"
    return 0
}

test_namespace_with_grab_word() {
    # Test if the word 'grab' in the source causes issues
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
        echo "✗ Double namespace created when source contains 'grab' word"
        rm -f "$temp_lib" "$result"
        return 1
    else
        echo "✓ No double namespace with 'grab' word in source"
        rm -f "$temp_lib" "$result"
        return 0
    fi
}

test_real_world_reproducer() {
    # Copy the EXACT source that's causing the problem
    local temp_lib=$(mktemp)
    
    # Use the actual downloaded source to reproduce the issue
    cp ~/.shellib/github.com/shellib/git/main/library.sh "$temp_lib" 2>/dev/null || {
        # Fallback if file doesn't exist
        cat > "$temp_lib" << 'EOF'
#!/bin/bash
is_github() {
    echo "test"
}
EOF
    }
    
    # Show what functions are detected
    echo "Functions detected in source:"
    grep -E "^[[:space:]]*([[:alnum:]_]+[[:space:]]*\(\)|function[[:space:]]+[[:alnum:]_]+)" "$temp_lib" | grep -v "::" | head -3
    
    # Apply translate_as
    local result=$(translate_as "$temp_lib" "as" "git")
    
    # Show the result for the first few functions
    echo "Functions in result:"
    grep -E "^[[:space:]]*.*::" "$result" | head -3
    
    # This should FAIL to demonstrate the bug
    if grep -q "git::git::" "$result"; then
        echo "✗ REAL REPRODUCER: Double namespace still being created"
        rm -f "$temp_lib" "$result"
        return 1
    else
        echo "✓ No double namespace in real case"
        rm -f "$temp_lib" "$result"
        return 0
    fi
}

# Run all tests
run_tests() {
    echo "Running tests for grab..."
    local failed=0
    
    test_find_host || failed=1
    test_find_organization || failed=1
    test_find_repository || failed=1
    test_find_path || failed=1
    test_find_version || failed=1
    test_to_clone_url || failed=1
    test_translate_as_simple || failed=1
    test_translate_as_with_alias || failed=1
    test_function_pattern_matching || failed=1
    test_namespace_with_grab_word || failed=1
    test_real_world_reproducer || failed=1
    
    if [ $failed -eq 0 ]; then
        echo "All tests passed!"
        return 0
    else
        echo "Some tests failed!"
        return 1
    fi
}

# Handle command line arguments
if [ "$1" = "--test" ]; then
    run_tests
    exit $?
fi

#Only run grab if script is not sourced and not testing
if [ -n "$1" ] && [ "$1" != "--test" ]; then
    do_grab $*
fi
