file(REMOVE_RECURSE "${SCRATCH}")
file(MAKE_DIRECTORY "${SCRATCH}")
file(COPY "${PROJECT}/" DESTINATION "${SCRATCH}")
execute_process(COMMAND "${GODOT}" --headless --editor --path "${SCRATCH}" --log-file "${LOG}"
    -- "${CANDIDATE}" "${SCRATCH}/bin/${LIBRARY}"
    RESULT_VARIABLE status OUTPUT_VARIABLE output ERROR_VARIABLE errors TIMEOUT 65)
if(EXISTS "${LOG}")
    file(READ "${LOG}" log)
endif()
set(transcript "${output}\n${errors}\n${log}")
if(NOT status STREQUAL "0" OR transcript MATCHES "ERROR:" OR
    NOT transcript MATCHES "Native reload integration passed")
    message(FATAL_ERROR "Native reload failed (${status})\n${transcript}")
endif()
