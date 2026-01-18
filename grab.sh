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
        # Get all TOP-LEVEL function definitions only, excluding those that already have any namespace
        # We detect top-level by ensuring the function definition is not indented (starts at column 0)
        # Pattern: start of line, optional "function" keyword, function name, then ()
        local functions=$(grep -E "^(function[[:space:]]+)?[[:alnum:]_]+[[:space:]]*\(\)" $tmp_source | grep -v "::" | cut -d "{" -f1 | cut -d "(" -f1 | sed "s/^function[[:space:]]*//g" | sed "s/[[:space:]]*$//g")
        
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
          # Replace function definitions first
          sed -i "s/^[[:space:]]*${func}()/${prefix}${separator}${func}()/g" "$tmp_source"
          sed -i "s/^[[:space:]]*function[[:space:]]\+${func}[[:space:]]*(/function ${prefix}${separator}${func}(/g" "$tmp_source"

          # Strategy for handling strings:
          # 1. First, transform command substitutions $(func) and `func` - these are ALWAYS executed
          # 2. Then, transform unquoted occurrences, but skip lines with plain quoted strings

          # Step 1: Transform inside command substitutions (these execute even inside strings)
          # Pattern: $(func) or $(func args)
          sed -i -E "s/\\$\\(([[:space:]]*)${func}([^[:alnum:]_])/\\$\\(\\1${prefix}${separator}${func}\\2/g" "$tmp_source"
          # Pattern: `func` or `func args`
          sed -i -E "s/\`([[:space:]]*)${func}([^[:alnum:]_])/\`\\1${prefix}${separator}${func}\\2/g" "$tmp_source"

          # Step 2: Transform unquoted function calls IN COMMAND POSITION ONLY
          # Skip:
          # 1. Lines with plain quoted strings
          # 2. Arguments to common commands (echo, cat, grep, etc.)

          # List of common commands where following words are arguments, not commands
          local arg_commands="echo|cat|grep|sed|awk|print|printf|rm|mv|cp|ls|find|test|read|export|local|declare|readonly"

          # Transform func ONLY when in command position:
          # - After |, ;, &&, ||, (, {, then, do, else
          # - At start of line
          # - NOT after common commands like echo, cat, etc.

          # Transform after pipe (command position in pipeline)
          # Don't check for arg_commands here because pipe creates new command context
          sed -i -E "/^[[:space:]]*#/! {
              /[\"'][^\"']*\\|.*${func}[^\"']*[\"']/! {
                  s/\\|([[:space:]]*)${func}([^[:alnum:]_]|$)/|\\1${prefix}${separator}${func}\\2/g
              }
          }" "$tmp_source"

          # Transform at start of line or after statement separators (command position)
          sed -i -E "/^[[:space:]]*#/! {
              /(=|${arg_commands})[[:space:]]*[\"'].*${func}.*[\"']/! {
                  /[\"'][^\"']*${func}[^\"']*[\"']/! {
                      /(${arg_commands})[[:space:]]+${func}/! {
                          s/(^|[[:space:]]*[;\(\{]|&&|\|\||then|do|else|elif|if|while|for|until)([[:space:]]*)${func}([^[:alnum:]_])/\\1\\2${prefix}${separator}${func}\\3/g
                      }
                  }
              }
          }" "$tmp_source"

          # Transform at very start of line (special case for common pattern)
          sed -i -E "/^[[:space:]]*#/! {
              /(${arg_commands})[[:space:]]+${func}/! {
                  /(=|${arg_commands})[[:space:]]*[\"'].*${func}.*[\"']/! {
                      /[\"'][^\"']*${func}[^\"']*[\"']/! {
                          s/^([[:space:]]+)${func}([^[:alnum:]_]|$)/\\1${prefix}${separator}${func}\\2/g
                      }
                  }
              }
          }" "$tmp_source"

          # Clean up any double namespacing that might have occurred
          sed -i -E "s/${prefix}${separator}${prefix}${separator}/${prefix}${separator}/g" "$tmp_source"

          # Handle normalization for functions with __ prefix
          local normalized=`echo $func | sed "s/^__//g"`
          if [ "$normalized" != "$func" ]; then
              sed -i "s/$prefix$separator$func/$prefix$separator$normalized/g" "$tmp_source"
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

if [ "${BASH_SOURCE[0]}" != "${0}" ]; then
    return
fi

# Run grab logic if arguments were provided
if [ $# -gt 0 ]; then
    do_grab "$@"
fi
