# Which slot is new: shared by both products' rauc-mark-good and by
# rpi-ap-updater (sourced, not run).
#
# A slot is new from its installation until the first boot from it has
# decided on it. RAUC's post-install handler (/usr/lib/rauc/post-install)
# writes the installed slot's boot name (A or B) to NEW_SLOT_FILE;
# rauc-mark-good judges the booted slot only if the file names it, and
# removes the file once it has decided. Every other boot keeps its slot.

NEW_SLOT_FILE=/data/rauc/new-slot

# The slot U-Boot booted: rauc.slot= on the kernel command line
booted_slot() {
    sed -n 's/.*rauc\.slot=\([^ ]*\).*/\1/p' /proc/cmdline
}

# The slot last installed and not yet decided on, if any
new_slot() {
    cat "$NEW_SLOT_FILE" 2> /dev/null
}

booted_slot_is_new() {
    [ -n "$(new_slot)" ] && [ "$(new_slot)" = "$(booted_slot)" ]
}

# The new slot has been decided on (kept, or marked bad), or rolled back
forget_new_slot() {
    rm -f "$NEW_SLOT_FILE"
    sync
}
