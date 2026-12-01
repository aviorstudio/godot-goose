execute_process(COMMAND "${GOOSE}" check --offline --diagnostics json "${FIXTURES}/invalid.goose"
    RESULT_VARIABLE status OUTPUT_VARIABLE diagnostics ERROR_VARIABLE errors TIMEOUT 20)
if(NOT status STREQUAL "1")
    message(FATAL_ERROR "Expected the invalid Goose source to be rejected\n${diagnostics}\n${errors}")
endif()
string(JSON file GET "${diagnostics}" 0 file)
string(JSON line GET "${diagnostics}" 0 line)
string(JSON severity GET "${diagnostics}" 0 severity)
if(NOT file MATCHES "invalid\\.goose$" OR NOT line EQUAL 2 OR NOT severity STREQUAL "error")
    message(FATAL_ERROR "Expected a diagnostic with the failing file, line and severity\n${diagnostics}")
endif()

execute_process(COMMAND "${GOOSE}" run "${BINDGEN}" --
    "${FIXTURES}/missing-api.json" "${OUTPUT}/unused.h" "${OUTPUT}/unused.goose" "${OUTPUT}/unused_virtuals.h"
    RESULT_VARIABLE status OUTPUT_VARIABLE output ERROR_VARIABLE errors TIMEOUT 20)
if(NOT status STREQUAL "1" OR NOT "${output}\n${errors}" MATCHES "API method missing: Node.get_node_or_null")
    message(FATAL_ERROR "Expected a useful error when Godot's API is missing a bound method\n${output}\n${errors}")
endif()
