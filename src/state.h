#ifndef STATE_H
#define STATE_H

#include <stdint.h>
#include <stdbool.h>

#define MAX_DISPLAYS 10
#define MAX_DISPLAY_NAME 64

// Event types that can trigger state updates
typedef enum {
    EVENT_MISSION_CONTROL_ACTIVE,
    EVENT_MISSION_CONTROL_INACTIVE,
    EVENT_DESKTOP_SWITCH,
    EVENT_DESKTOP_ADDED,
    EVENT_DESKTOP_REMOVED,
    EVENT_INITIAL_STATE
} EventType;

// Display signature - unique identifier based on position and size
typedef struct {
    int32_t x;
    int32_t y;
    uint32_t width;
    uint32_t height;
} DisplaySignature;

// State of a single display
typedef struct {
    uint32_t display_id;
    DisplaySignature signature;
    uint32_t current_desktop;  // Which desktop is currently active
    uint32_t desktop_count;    // Total number of desktops on this display
    char display_name[MAX_DISPLAY_NAME];
    bool is_main;
} DisplayState;

// Complete system state
typedef struct {
    uint32_t display_count;
    DisplayState displays[MAX_DISPLAYS];
    bool mission_control_active;
    uint32_t active_display_id;  // Display with mouse (active for desktop switches)
} SystemState;

// Callback function type
typedef void (*StateCallback)(EventType event_type, const SystemState* state);

// Read current state from the system
SystemState* read_current_state(void);
void free_state(SystemState* state);

// Callback registration
void register_state_callback(StateCallback callback);
void unregister_state_callback(void);

// Notify system of state change (reads state and calls callback)
void notify_state_change(EventType event_type);

// Notify desktop switch with specific display
void notify_desktop_switch(uint32_t display_id);

// Get event type as string for debugging
const char* event_type_to_string(EventType event_type);

#endif