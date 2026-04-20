#!/bin/bash
# Test Eweka credentials via an NNTP-over-SSL login against news.eweka.nl.
# Uses Python's nntplib because curl/openssl don't speak AUTHINFO.

validate_eweka() {
    local user=$1 pass=$2 result rc

    bar
    info "Connecting to news.eweka.nl:563 (SSL)..."

    result=$(EWEKA_CHECK_USER="$user" EWEKA_CHECK_PASS="$pass" python3 -c "
import os, sys
try:
    import nntplib, ssl
    ctx = ssl.create_default_context()
    conn = nntplib.NNTP_SSL('news.eweka.nl', 563, timeout=15, ssl_context=ctx)
    conn.login(os.environ['EWEKA_CHECK_USER'], os.environ['EWEKA_CHECK_PASS'])
    conn.quit()
    print('OK')
except nntplib.NNTPPermanentError as e:
    print(f'AUTH_FAIL:{e}')
except nntplib.NNTPTemporaryError as e:
    print(f'AUTH_FAIL:{e}')
except Exception as e:
    print(f'CONN_FAIL:{e}')
" 2>/dev/null)
    rc=$?

    if [[ $rc -ne 0 || -z "$result" ]]; then
        error "Could not run NNTP test — is Python 3 installed?"
        return 1
    fi

    case "$result" in
        OK) success "Eweka credentials verified"; return 0 ;;
        AUTH_FAIL:*) error "Eweka authentication failed"; info "${result#AUTH_FAIL:}"; return 1 ;;
        CONN_FAIL:*) error "Could not connect to Eweka";   info "${result#CONN_FAIL:}"; return 1 ;;
        *)           error "Unexpected response: $result"; return 1 ;;
    esac
}
