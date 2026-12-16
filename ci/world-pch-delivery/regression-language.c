#ifdef __cplusplus
#error The language-isolation fixture must be compiled as genuine C.
#endif

#include <stddef.h>

struct world_pch_regression_value { char value; };

int opencv_world_pch_regression_c(void)
{
    return sizeof(char) == 1 && offsetof(struct world_pch_regression_value, value) == 0;
}
