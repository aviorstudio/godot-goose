# A different path for each binary also makes dyld load a fresh image on macOS.
file(SHA256 "${LIBRARY}" digest)
string(SUBSTRING "${digest}" 0 16 revision)
get_filename_component(basename "${LIBRARY}" NAME_WE)
get_filename_component(suffix "${LIBRARY}" LAST_EXT)
set(staged "${basename}-${revision}${suffix}")
file(COPY_FILE "${LIBRARY}" "${PROJECT}/bin/${staged}" ONLY_IF_DIFFERENT)
file(WRITE "${PROJECT}/${TARGET}.gdextension.next"
    "[configuration]\nentry_symbol = \"goose_project_init\"\ncompatibility_minimum = \"4.7.2\"\nreloadable = true\n\n[libraries]\n${FEATURE} = \"res://bin/${staged}\"\n")
file(RENAME "${PROJECT}/${TARGET}.gdextension.next" "${PROJECT}/${TARGET}.gdextension")
