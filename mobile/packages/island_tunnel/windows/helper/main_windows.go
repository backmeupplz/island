package main

import (
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"syscall"
	"time"
)

const usage = `island-helper install     install the helper as a service, or replace the one installed, and start it
island-helper uninstall   remove the service; the keys it keeps stay in Program Files\island\Data
island-helper run         serve the app's tunnel, keys and lock key on a named pipe
island-helper call        send one JSON request from standard input and print the reply
island-helper watch       print each event the helper pushes, one JSON object a line`

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, usage)
		os.Exit(2)
	}
	if err := command(os.Args[1], os.Args[2:]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func command(name string, arguments []string) error {
	options := flag.NewFlagSet(name, flag.ExitOnError)
	pipe := options.String("pipe", defaultPipe, "the helper's pipe")
	switch name {
	case "install":
		return install()
	case "uninstall":
		return uninstall()
	case "run":
		kept, err := home()
		if err != nil {
			return err
		}
		network := options.String("interface", "island", "the WireGuard adapter the helper owns")
		state := options.String("state", filepath.Join(kept, "Data"), "where the lock keys are kept, readable by SYSTEM alone")
		forgetAfter := options.Duration("forget-after", 5*time.Minute, "how long without a word from the app before direct neighbours are dropped")
		options.Parse(arguments)
		return run(settings{*pipe, *network, *state, *forgetAfter})
	case "consent":
		if len(arguments) != 1 {
			return fmt.Errorf("consent needs a reason")
		}
		answer, err := consent(arguments[0])
		var failure syscall.Errno
		switch {
		case err == nil:
			os.Exit(consentCode + int(answer))
		case errors.As(err, &failure):
			os.Exit(int(failure))
		}
		return err
	case "call":
		options.Parse(arguments)
		body, err := io.ReadAll(os.Stdin)
		if err != nil {
			return err
		}
		return ask(*pipe, body, false)
	case "watch":
		options.Parse(arguments)
		return ask(*pipe, []byte(`{"call":"watch"}`), true)
	}
	return fmt.Errorf("no such command: %s\n%s", name, usage)
}

func ask(pipe string, body []byte, events bool) error {
	connection, err := dial(pipe)
	if err != nil {
		return err
	}
	defer connection.Close()
	if err := writeBytes(connection, body); err != nil {
		return err
	}
	for {
		answer, err := readFrame(connection)
		if err != nil {
			return err
		}
		fmt.Println(string(answer))
		var told struct{ Reply string }
		if err := json.Unmarshal(answer, &told); err != nil {
			return err
		}
		if told.Reply == "error" {
			os.Exit(1)
		}
		if !events {
			return nil
		}
	}
}
