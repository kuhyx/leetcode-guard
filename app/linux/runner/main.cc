#include "my_application.h"

int main(int argc, char** argv) {
  // One pixel of the lock is one pixel of the screen: it is placed over the
  // monitors by their own coordinates, and picks its text size by itself.
  g_setenv("GDK_SCALE", "1", TRUE);
  g_setenv("GDK_DPI_SCALE", "1", TRUE);
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
