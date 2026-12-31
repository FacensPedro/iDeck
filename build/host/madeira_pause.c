/* iDeck's entry points for Madeira 0.3.6's in-game Pause (DXMT holds the next
 * picture, the audio endpoint plays silence). The references here keep the
 * engine functions linked; Swift looks these two up by name. */
void madeira_game_pause_set(int on);
int madeira_game_pause_waiting(void);
void madeira_audio_set_paused(int paused);

__attribute__((used, visibility("default"))) void ideck_game_pause(int on)
{
    madeira_game_pause_set(on);
    madeira_audio_set_paused(on);
}

__attribute__((used, visibility("default"))) int ideck_game_pause_waiting(void)
{
    return madeira_game_pause_waiting();
}
