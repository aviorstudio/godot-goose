namespace godot;

import .values;
import std;

struct StateEntry<T> {
    detail_id: u64,
    detail_state: T,
}

root struct InstanceStates<T> {
    detail_entries: StateEntry<T>[>..] = [],
}

fn detail_state_index<T>(states: const InstanceStates<T>&, id: u64) -> i64 {
    return lower_bound(states.detail_entries[..]) { entry => entry.detail_id < id };
}

fn add_state<T>(states: InstanceStates<T>&, id: u64, state: T) -> bool {
    if id == 0 { return false; }
    let index = detail_state_index(states, id);
    if index < states.detail_entries.len && states.detail_entries[index].detail_id == id { return false; }
    insert_at(states.detail_entries, index, StateEntry<T> { id, state });
    return true;
}

fn with_state<T, Use: fn(T&)>(states: InstanceStates<T>&, id: u64) -> bool {
    let index = detail_state_index(states, id);
    if index == states.detail_entries.len || states.detail_entries[index].detail_id != id { return false; }
    Use(&states.detail_entries[index].detail_state);
    return true;
}

fn remove_state<T>(states: InstanceStates<T>&, id: u64) -> bool {
    let index = detail_state_index(states, id);
    if index == states.detail_entries.len || states.detail_entries[index].detail_id != id { return false; }
    remove_at(states.detail_entries, index);
    return true;
}

// Field names and boxed default types become Inspector property metadata.
fn define_properties<T>(class_id: i64, defaults: T) -> bool {
    const for <Name, Field> in fields<T> {
        if !define_property(class_id, Name, box(defaults.Field)) { return false; }
    }
    return true;
}
