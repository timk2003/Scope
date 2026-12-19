#include <libxml/HTMLparser.h>
#include <libxml/tree.h>

static inline void scope_xml_free(void *pointer) { xmlFree(pointer); }
