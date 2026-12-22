package main

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

const logLimit = 1_000_000

// Windows does not replace a file that is being read, so every read and write of one takes files.
type state struct {
	directory string
	files     sync.Mutex
	making    sync.Mutex
}

func (kept *state) path(kind, user string) string {
	return filepath.Join(kept.directory, kind+"-"+user)
}

func (kept *state) read(path string) ([]byte, error) {
	kept.files.Lock()
	defer kept.files.Unlock()
	return os.ReadFile(path)
}

func (kept *state) replace(path string, content []byte) error {
	kept.files.Lock()
	defer kept.files.Unlock()
	fresh := path + ".new"
	file, err := os.OpenFile(fresh, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0o600)
	if err != nil {
		return err
	}
	_, err = file.Write(content)
	if err = errors.Join(err, file.Sync(), file.Close()); err != nil {
		return err
	}
	return os.Rename(fresh, path)
}

func (kept *state) secretFile(user, key string) (string, error) {
	if key == "" || len(key) > 100 {
		return "", problem{tunnelProblem, fmt.Sprintf("not a key the helper keeps: %.40s", key)}
	}
	return filepath.Join(kept.path("secrets", user), hex.EncodeToString([]byte(key))), nil
}

func (kept *state) secretRead(user, key string) (fields, error) {
	path, err := kept.secretFile(user, key)
	if err != nil {
		return nil, err
	}
	stored, err := kept.read(path)
	if errors.Is(err, fs.ErrNotExist) {
		return reply("kept", fields{"value": nil}), nil
	}
	if err != nil {
		return nil, fmt.Errorf("the secret cannot be read: %w", err)
	}
	return reply("kept", fields{"value": string(stored)}), nil
}

func (kept *state) secretWrite(user, key, value string) error {
	path, err := kept.secretFile(user, key)
	if err != nil {
		return err
	}
	if err := errors.Join(os.MkdirAll(filepath.Dir(path), 0o700), kept.replace(path, []byte(value))); err != nil {
		return fmt.Errorf("the secret cannot be kept: %w", err)
	}
	return nil
}

func (kept *state) secretDelete(user, key string) error {
	path, err := kept.secretFile(user, key)
	if err != nil {
		return err
	}
	kept.files.Lock()
	defer kept.files.Unlock()
	if err := os.Remove(path); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return fmt.Errorf("the secret cannot be removed: %w", err)
	}
	return nil
}

func (kept *state) lockKey(user string) (lockKey, error) {
	seeds, err := kept.read(kept.path("lock", user))
	if errors.Is(err, fs.ErrNotExist) {
		return lockKey{}, problem{noLock, "this device has no lock key"}
	}
	if err != nil {
		return lockKey{}, problem{lockProblem, "the lock key cannot be read"}
	}
	key, err := lockFromSeeds(seeds)
	if err != nil {
		return lockKey{}, problem{lockProblem, "the lock key is damaged"}
	}
	return key, nil
}

func missing(err error) bool {
	var failure problem
	return errors.As(err, &failure) && failure.code == noLock
}

func (kept *state) lockPublic(user string) (fields, error) {
	key, err := kept.lockKey(user)
	if missing(err) {
		return reply("lock", fields{"lock": nil}), nil
	}
	if err != nil {
		return nil, err
	}
	return reply("lock", fields{"lock": key.public()}), nil
}

func (kept *state) lockCreate(user string) (fields, error) {
	kept.making.Lock()
	defer kept.making.Unlock()
	if _, err := kept.lockKey(user); missing(err) {
		seeds := make([]byte, seedsLength)
		rand.Read(seeds)
		if err := kept.replace(kept.path("lock", user), seeds); err != nil {
			return nil, problem{lockProblem, "the lock key could not be kept: " + err.Error()}
		}
	}
	return kept.lockPublic(user)
}

func (kept *state) wanted(user string) bool {
	choice, err := kept.read(kept.path("wanted", user))
	if err != nil {
		// Only a choice never made means on; one that cannot be read starts nothing.
		return errors.Is(err, fs.ErrNotExist)
	}
	return string(choice) != "off"
}

func (kept *state) setWanted(user string, on bool) error {
	choice := "off"
	if on {
		choice = "on"
	}
	return kept.replace(kept.path("wanted", user), []byte(choice))
}

type entry struct {
	user     string
	origin   string
	category string
	failed   bool
	message  string
}

func (each entry) line(now time.Time) string {
	mark := ""
	if each.failed {
		mark = " error"
	}
	return now.Format("2006-01-02T15:04:05.000-07:00") + " " + each.origin + " " + each.category + mark + ": " + strings.ReplaceAll(each.message, "\n", " ")
}

func (kept *state) record(each entry) (string, error) {
	line := each.line(time.Now())
	path := kept.path("log", each.user)
	kept.files.Lock()
	defer kept.files.Unlock()
	if held, err := os.Stat(path); err == nil && held.Size() >= logLimit {
		if err := os.Rename(path, path+".1"); err != nil {
			return line, err
		}
	}
	file, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_APPEND, 0o600)
	if err != nil {
		return line, err
	}
	_, err = file.WriteString(line + "\n")
	return line, errors.Join(err, file.Close())
}

func (kept *state) readLog(user string) string {
	kept.files.Lock()
	defer kept.files.Unlock()
	path := kept.path("log", user)
	older, _ := os.ReadFile(path + ".1")
	newer, _ := os.ReadFile(path)
	return strings.ToValidUTF8(string(older)+string(newer), "�")
}
