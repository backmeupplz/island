package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"syscall"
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
	switch name {
	case "install":
		return install()
	case "uninstall":
		return uninstall()
	case "run":
		return run()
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
		body, err := io.ReadAll(os.Stdin)
		if err != nil {
			return err
		}
		return ask(body, false)
	case "watch":
		return ask([]byte(`{"call":"watch"}`), true)
	}
	return fmt.Errorf("no such command: %s\n%s", name, usage)
}

func ask(body []byte, events bool) error {
	connection, err := dial(pipeName)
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
