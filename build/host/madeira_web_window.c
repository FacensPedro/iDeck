/* iDeck host implementation of Madeira 0.3.6's in-game web window, which
 * upstream writes in Swift (WebWindow.swift). iDeck does not carry it: the
 * address is refused, so Wine's own webview2loader stays in place. */
int madeira_web_window_start(int *port, char *key, int size)
{
    (void)port;
    (void)key;
    (void)size;
    return 0;
}

void madeira_web_window_stop(void)
{
}
