#ifndef TEUM_NATIVE_H
#define TEUM_NATIVE_H
#include <stdint.h>
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
int32_t teum_day_slot(int32_t hour,int32_t minute,int32_t width_minutes);
int32_t teum_weekday_index(int32_t weekday,int32_t first);
int32_t teum_days_in_month(int32_t year,int32_t month);
int32_t teum_days_in_year(int32_t year);
int32_t teum_day_of_year(int32_t year,int32_t month,int32_t day);
int32_t teum_epoch_day(int32_t year,int32_t month,int32_t day);
int32_t teum_dday(int32_t today,int32_t target);
int32_t teum_note_chars(const uint8_t *utf8,size_t len);
int32_t teum_note_visible(int32_t chars,int32_t audio,int32_t media,int32_t deleted);
int32_t teum_intensity(int32_t chars);
int32_t teum_intensity_max(int32_t level);
int32_t teum_alarm_valid(int32_t hour,int32_t minute,int32_t mask);
int32_t teum_alarm_evening(int32_t hour);
int32_t teum_should_purge(double deleted_seconds,double now_seconds);
int32_t teum_trash_days(void);
int32_t teum_milestone(int32_t index);
int32_t teum_join(int32_t a,int32_t b,int32_t limit,double gap,double max_gap,int32_t same_day,int32_t has_media);
int32_t teum_matches(int64_t stamp,int64_t from,int64_t to,int32_t chars,int32_t min_count,int32_t max_count,int32_t iso_day,int32_t iso_mask);
int32_t teum_contains(const uint8_t *text,size_t len,const uint8_t *query,size_t qlen);
/* out has space for 10 integers. Missing milestone dates are INT32_MIN. */
void teum_streak(const int32_t *days,size_t count,int32_t today,int32_t *out);
/* In-place authenticated file, 1 on success, 0 on error. The raw key is 32 bytes.
   len is ALWAYS the encrypted length. For encrypt=1, provide the plaintext followed by
   OVERHEAD bytes of spare space. For encrypt=0, read len-OVERHEAD bytes after success. */
#define TEUM_BACKUP_OVERHEAD 60
int32_t teum_backup_crypt(int32_t encrypt, const uint8_t *key, size_t key_len, uint8_t *buffer, size_t len);
/* JSON object in and out, both NUL-terminated UTF-8. Free the response exactly once. */
char *teum_call(const char *request);
void teum_free(char *response);
#ifdef __cplusplus
}
#endif
#endif
