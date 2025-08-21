#ifndef DISPLAY_INFO_H
#define DISPLAY_INFO_H

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    uint32_t id;
    uint32_t width;
    uint32_t height;
    bool is_main;
} DisplayInfoC;

// Get all connected displays
DisplayInfoC* get_display_info(uint32_t* count);

// Free the display info array
void free_display_info(DisplayInfoC* displays);

#endif